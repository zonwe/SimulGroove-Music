using System.Text;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;
using Music.Api.Models;

namespace Music.Api.Services.OnlineMusic;

public enum OnlineMusicSearchFailure
{
    Disabled,

    /// <summary>sidecar 不可用、返回非成功状态或响应非法。</summary>
    ServiceUnavailable,

    /// <summary>sidecar 正常响应，但所选来源都没有可用结果。</summary>
    SourcesUnavailable,

    /// <summary>熔断器正在拒绝 search 操作，需要等待恢复窗口。</summary>
    CircuitOpen,

    Timeout
}

public sealed class OnlineMusicSearchException(
    OnlineMusicSearchFailure failure,
    string message) : Exception(message)
{
    public OnlineMusicSearchFailure Failure { get; } = failure;
}

public interface IOnlineMusicSearchService
{
    bool Enabled { get; }
    IReadOnlyList<string> AllowedSources { get; }
    int MaxResults { get; }

    Task<OnlineMusicSearchResponse> SearchAsync(
        OnlineMusicSearchQuery query,
        CancellationToken cancellationToken);
}

public sealed class OnlineMusicSearchService : IOnlineMusicSearchService
{
    // go-music-dl 的集成搜索接口一次只接受 8 个来源、最多回 50 条，而白名单可以更长。
    // 因此这里按批并发拉取，把各批结果合并成一个结果池，再由本服务自己发游标：
    // sidecar 的游标绑定的是单次请求（关键词 + 那批来源），透传给客户端会让
    // "翻页"跳到另一组来源上，所以必须由服务层统一分页。
    private const int SidecarMaxSourcesPerCall = 8;
    private const int SidecarMaxItemsPerCall = 50;
    private const int MaxSidecarPagesPerBatch = 4;
    private const int MaxPoolItems = 200;
    private const string PoolFingerprintPrefix = "online-music-pool:fp:";
    private const string PoolIdPrefix = "online-music-pool:id:";

    private readonly IOnlineMusicGateway _gateway;
    private readonly IMemoryCache _cache;
    private readonly OnlineMusicOptions _options;

    public OnlineMusicSearchService(
        IOnlineMusicGateway gateway,
        IMemoryCache cache,
        IOptions<OnlineMusicOptions> options)
    {
        _gateway = gateway;
        _cache = cache;
        _options = options.Value;
        AllowedSources = _options.AllowedSources
            .Where(source => !string.IsNullOrWhiteSpace(source))
            .Select(source => source.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();
    }

    public bool Enabled => _options.Enabled;
    public IReadOnlyList<string> AllowedSources { get; }
    public int MaxResults => Math.Clamp(_options.MaxResults, 1, 100);

    public async Task<OnlineMusicSearchResponse> SearchAsync(
        OnlineMusicSearchQuery query,
        CancellationToken cancellationToken)
    {
        if (!Enabled)
        {
            throw new OnlineMusicSearchException(
                OnlineMusicSearchFailure.Disabled,
                "在线音乐功能未启用。");
        }

        // 游标页直接读结果池，不再打 sidecar：翻页不应该按新的来源组合重新搜索。
        if (!string.IsNullOrWhiteSpace(query.Cursor))
        {
            return ServeCursorPage(query.Cursor, query.Limit);
        }

        var sources = NormalizeSources(query.Sources);
        var fingerprint = BuildFingerprint(query.Query, sources);
        if (_cache.TryGetValue<SearchPool>(PoolFingerprintPrefix + fingerprint, out var cached) &&
            cached is not null)
        {
            return BuildPage(cached, 0, query.Limit);
        }

        var collected = await CollectAsync(query.Query, sources, cancellationToken);
        if (collected.Items.Count == 0 && collected.Warnings.Count > 0)
        {
            throw new OnlineMusicSearchException(
                OnlineMusicSearchFailure.SourcesUnavailable,
                "所选在线音乐来源暂时均不可用。");
        }

        var pool = new SearchPool(
            Guid.NewGuid().ToString("N"),
            collected.Items,
            collected.Warnings);
        var ttl = TimeSpan.FromSeconds(Math.Clamp(_options.SearchCacheSeconds, 1, 300));
        // 同一个池按指纹和随机 id 各存一份：指纹用于命中首次搜索，id 用于游标翻页。
        // 两处引用同一个对象，不额外复制结果。
        _cache.Set(PoolFingerprintPrefix + fingerprint, pool, ttl);
        _cache.Set(PoolIdPrefix + pool.Id, pool, ttl);
        return BuildPage(pool, 0, query.Limit);
    }

    /// <summary>
    /// 按 sidecar 的单次来源上限分批并发搜索，并合并成一个交错排序的结果池。
    /// 单批失败只降级成该批来源的警告；全部批次都失败时才抛出，让调用方按
    /// 超时/熔断/不可用分别处理。
    /// </summary>
    private async Task<CollectedResults> CollectAsync(
        string queryText,
        IReadOnlyList<string> sources,
        CancellationToken cancellationToken)
    {
        var batches = ChunkSources(sources);
        var outcomes = await Task.WhenAll(batches.Select(batch =>
            SearchBatchAsync(queryText, batch, cancellationToken)));

        var failed = outcomes.Where(outcome => outcome.Items.Count == 0 && outcome.Failure is not null).ToArray();
        if (failed.Length == outcomes.Length && outcomes.Length > 0)
        {
            throw MapFailure(failed);
        }

        var itemsBySource = new Dictionary<string, List<OnlineMusicTrackResponse>>(
            StringComparer.OrdinalIgnoreCase);
        var warnings = new List<OnlineMusicWarningResponse>();
        var seenWarnings = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        foreach (var outcome in outcomes)
        {
            if (outcome.Items.Count == 0 && outcome.Failure is not null)
            {
                foreach (var source in outcome.Sources)
                {
                    AddWarning(warnings, seenWarnings, source);
                }
                continue;
            }

            foreach (var item in outcome.Items)
            {
                if (!itemsBySource.TryGetValue(item.Provider, out var list))
                {
                    list = [];
                    itemsBySource[item.Provider] = list;
                }
                list.Add(item);
            }

            foreach (var warning in outcome.Warnings)
            {
                if (!seenWarnings.Add(warning.Provider))
                {
                    continue;
                }
                warnings.Add(warning);
            }
        }

        // 与 sidecar 一致：来源之间轮流取，避免先配的来源把整页塞满。
        var items = new List<OnlineMusicTrackResponse>();
        var seenTracks = new HashSet<string>(StringComparer.Ordinal);
        for (var index = 0; items.Count < MaxPoolItems; index++)
        {
            var added = false;
            foreach (var source in sources)
            {
                if (!itemsBySource.TryGetValue(source, out var list) || index >= list.Count)
                {
                    continue;
                }
                var item = list[index];
                // 同一批里不同来源可能给出同一个 (来源, 曲目 ID)，去重避免重复行。
                if (!seenTracks.Add(item.Provider + "\x00" + item.TrackId))
                {
                    continue;
                }
                items.Add(item);
                added = true;
                if (items.Count == MaxPoolItems)
                {
                    break;
                }
            }
            if (!added) break;
        }

        return new CollectedResults(items, warnings);
    }

    private async Task<BatchOutcome> SearchBatchAsync(
        string queryText,
        IReadOnlyList<string> sources,
        CancellationToken cancellationToken)
    {
        var items = new List<OnlineMusicTrackResponse>();
        var warnings = new List<OnlineMusicWarningResponse>();
        string? cursor = null;
        try
        {
            // sidecar 一页最多 50 条，但一批来源的真实结果池通常更大。它的游标请求
            // 直接读自己的结果页缓存，不会重新打上游，所以这里可以把一批取完；
            // 不取完会白白丢掉每个来源的第二页结果，搜索看起来还是"很少"。
            for (var page = 0; page < MaxSidecarPagesPerBatch; page++)
            {
                var response = await _gateway.SearchAsync(
                    new OnlineMusicSearchQuery(queryText, sources, SidecarMaxItemsPerCall, cursor),
                    cancellationToken);
                items.AddRange(response.Items);
                warnings.AddRange(response.Warnings);
                cursor = response.NextCursor;
                if (string.IsNullOrWhiteSpace(cursor) || response.Items.Count == 0)
                {
                    break;
                }
            }
            return new BatchOutcome(sources, items, warnings, null);
        }
        catch (OnlineMusicGatewayException exception)
        {
            // 已经拿到的页仍然可用：部分结果比整批丢弃更接近用户预期。
            return new BatchOutcome(sources, items, warnings, exception);
        }
    }

    private static OnlineMusicSearchException MapFailure(IReadOnlyList<BatchOutcome> failures)
    {
        var failure = failures
            .Select(outcome => outcome.Failure!.Failure)
            .OrderBy(value => value switch
            {
                // 熔断和超时对用户最有指导意义，优先暴露，避免被普通不可用盖掉。
                OnlineMusicGatewayFailure.CircuitOpen => 0,
                OnlineMusicGatewayFailure.Timeout => 1,
                _ => 2
            })
            .First();

        return failure switch
        {
            OnlineMusicGatewayFailure.Timeout => new OnlineMusicSearchException(
                OnlineMusicSearchFailure.Timeout,
                "go-music-dl sidecar request timed out."),
            OnlineMusicGatewayFailure.CircuitOpen => new OnlineMusicSearchException(
                OnlineMusicSearchFailure.CircuitOpen,
                "go-music-dl sidecar circuit is open."),
            _ => new OnlineMusicSearchException(
                OnlineMusicSearchFailure.ServiceUnavailable,
                "go-music-dl sidecar is unavailable.")
        };
    }

    private static void AddWarning(
        List<OnlineMusicWarningResponse> warnings,
        HashSet<string> seen,
        string source)
    {
        if (!seen.Add(source))
        {
            return;
        }
        warnings.Add(new OnlineMusicWarningResponse(
            source,
            "online_music_source_unavailable",
            "该来源暂时不可用。"));
    }

    private OnlineMusicSearchResponse ServeCursorPage(string cursor, int limit)
    {
        if (!TryDecodeCursor(cursor, out var poolId, out var offset) ||
            !_cache.TryGetValue<SearchPool>(PoolIdPrefix + poolId, out var pool) ||
            pool is null)
        {
            // 结果池已过期或游标来自另一次搜索：按空页收尾，让客户端显示“没有更多”，
            // 而不是返回 400 让客户端反复重试同一个失效游标。
            return new OnlineMusicSearchResponse([], false, [], null);
        }

        return BuildPage(pool, offset, limit);
    }

    private static OnlineMusicSearchResponse BuildPage(SearchPool pool, int offset, int limit)
    {
        if (offset < 0 || offset > pool.Items.Count)
        {
            offset = pool.Items.Count;
        }
        var end = Math.Min(offset + limit, pool.Items.Count);
        var items = new List<OnlineMusicTrackResponse>(Math.Max(0, end - offset));
        for (var index = offset; index < end; index++)
        {
            items.Add(pool.Items[index]);
        }

        var nextCursor = end < pool.Items.Count ? EncodeCursor(pool.Id, end) : null;
        return new OnlineMusicSearchResponse(
            items,
            items.Count > 0 && pool.Warnings.Count > 0,
            pool.Warnings,
            nextCursor);
    }

    private static IReadOnlyList<string> NormalizeSources(IReadOnlyList<string> sources) =>
        sources
            .Where(source => !string.IsNullOrWhiteSpace(source))
            .Select(source => source.Trim())
            .Distinct(StringComparer.OrdinalIgnoreCase)
            .ToArray();

    private static IReadOnlyList<IReadOnlyList<string>> ChunkSources(IReadOnlyList<string> sources)
    {
        var batches = new List<IReadOnlyList<string>>();
        for (var index = 0; index < sources.Count; index += SidecarMaxSourcesPerCall)
        {
            var size = Math.Min(SidecarMaxSourcesPerCall, sources.Count - index);
            var batch = new string[size];
            for (var offset = 0; offset < size; offset++)
            {
                batch[offset] = sources[index + offset];
            }
            batches.Add(batch);
        }
        return batches;
    }

    private static string BuildFingerprint(string query, IReadOnlyList<string> sources) =>
        query + "\x00" + string.Join('\x00', sources);

    private static string EncodeCursor(string poolId, int offset) =>
        Convert.ToBase64String(Encoding.UTF8.GetBytes($"{poolId}.{offset}"))
            .TrimEnd('=')
            .Replace('+', '-')
            .Replace('/', '_');

    private static bool TryDecodeCursor(string cursor, out string poolId, out int offset)
    {
        poolId = string.Empty;
        offset = 0;
        var normalized = cursor.Trim().Replace('-', '+').Replace('_', '/');
        normalized = (normalized.Length % 4) switch
        {
            2 => normalized + "==",
            3 => normalized + "=",
            _ => normalized
        };

        string raw;
        try
        {
            raw = Encoding.UTF8.GetString(Convert.FromBase64String(normalized));
        }
        catch (FormatException)
        {
            return false;
        }

        var separator = raw.LastIndexOf('.');
        if (separator <= 0)
        {
            return false;
        }
        poolId = raw[..separator];
        return int.TryParse(raw[(separator + 1)..], out offset) && offset >= 0;
    }

    private sealed record SearchPool(
        string Id,
        IReadOnlyList<OnlineMusicTrackResponse> Items,
        IReadOnlyList<OnlineMusicWarningResponse> Warnings);

    private sealed record CollectedResults(
        IReadOnlyList<OnlineMusicTrackResponse> Items,
        IReadOnlyList<OnlineMusicWarningResponse> Warnings);

    private sealed record BatchOutcome(
        IReadOnlyList<string> Sources,
        IReadOnlyList<OnlineMusicTrackResponse> Items,
        IReadOnlyList<OnlineMusicWarningResponse> Warnings,
        OnlineMusicGatewayException? Failure);
}
