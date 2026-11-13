using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Options;
using Microsoft.VisualStudio.TestTools.UnitTesting;
using Music.Api.Models;
using Music.Api.Services.OnlineMusic;

namespace Music.Api.Tests;

[TestClass]
public sealed class OnlineMusicSearchServiceTests
{
    [TestMethod]
    public async Task SearchCachesIdenticalQueries()
    {
        var gateway = new FakeGateway(_ => new OnlineMusicSearchResponse(
            [Track("source-a", "1", "Song")],
            false,
            [],
            null));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache);
        var query = new OnlineMusicSearchQuery("Song", ["source-a"], 20, null);

        await service.SearchAsync(query, CancellationToken.None);
        await service.SearchAsync(query, CancellationToken.None);

        Assert.AreEqual(1, gateway.CallCount);
    }

    [TestMethod]
    public async Task SearchTreatsAllSourceWarningsAsSourcesUnavailable()
    {
        var gateway = new FakeGateway(_ => new OnlineMusicSearchResponse(
            [],
            false,
            [new OnlineMusicWarningResponse("source-a", "online_music_source_unavailable", "Unavailable")],
            null));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache);

        var exception = await Assert.ThrowsAsync<OnlineMusicSearchException>(() =>
            service.SearchAsync(
                new OnlineMusicSearchQuery("Song", ["source-a"], 20, null),
                CancellationToken.None));

        // 来源全挂是"来源"层面的结果，必须与"sidecar 不可用"区分开，
        // 否则用户无法判断该重试还是该换关键词。
        Assert.AreEqual(OnlineMusicSearchFailure.SourcesUnavailable, exception.Failure);
    }

    [TestMethod]
    public async Task SearchReportsCircuitOpenSeparatelyFromServiceFailure()
    {
        var gateway = new FakeGateway(_ => throw new OnlineMusicGatewayException(
            OnlineMusicGatewayFailure.CircuitOpen,
            "go-music-dl sidecar circuit is open."));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache);

        var exception = await Assert.ThrowsAsync<OnlineMusicSearchException>(() =>
            service.SearchAsync(
                new OnlineMusicSearchQuery("Song", ["source-a"], 20, null),
                CancellationToken.None));

        Assert.AreEqual(OnlineMusicSearchFailure.CircuitOpen, exception.Failure);
    }

    [TestMethod]
    public async Task SearchSplitsSourcesIntoBatchesTheSidecarAccepts()
    {
        // go-music-dl 一次最多 8 个来源；白名单超过 8 个时必须分批，而不是整单失败。
        var sources = Enumerable.Range(0, 10).Select(index => $"source-{index}").ToArray();
        var gateway = new FakeGateway(query => new OnlineMusicSearchResponse(
            query.Sources.Select(source => Track(source, "1", source)).ToArray(),
            false,
            [],
            null));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache, sources);

        var result = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", sources, 20, null),
            CancellationToken.None);

        Assert.AreEqual(2, gateway.CallCount);
        CollectionAssert.AreEqual(
            new[] { 8, 2 },
            gateway.Batches.Select(batch => batch.Count).ToArray());
        Assert.AreEqual(10, result.Items.Count);
        // 交错排序：来源顺序必须被保留，不能按批次成块堆在一起。
        CollectionAssert.AreEqual(
            sources,
            result.Items.Select(item => item.Provider).ToArray());
    }

    [TestMethod]
    public async Task SearchPagesMergedPoolWithoutRefetchingBatches()
    {
        var sources = Enumerable.Range(0, 10).Select(index => $"source-{index}").ToArray();
        var gateway = new FakeGateway(query => new OnlineMusicSearchResponse(
            query.Sources.Select(source => Track(source, "1", source)).ToArray(),
            false,
            [],
            null));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache, sources);

        var first = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", sources, 3, null),
            CancellationToken.None);

        Assert.AreEqual(3, first.Items.Count);
        Assert.IsFalse(string.IsNullOrEmpty(first.NextCursor));

        var second = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", sources, 3, first.NextCursor),
            CancellationToken.None);

        Assert.AreEqual(3, second.Items.Count);
        // 翻页来自服务自己的结果池；重新回源会让顺序漂移并放大上游压力。
        Assert.AreEqual(2, gateway.CallCount);
        CollectionAssert.AreEqual(
            new[] { "source-3", "source-4", "source-5" },
            second.Items.Select(item => item.Provider).ToArray());
    }

    [TestMethod]
    public async Task SearchReturnsEmptyPageWhenCursorOutlivesItsPool()
    {
        var gateway = new FakeGateway(query => new OnlineMusicSearchResponse(
            query.Sources.Select(source => Track(source, "1", source)).ToArray(),
            false,
            [],
            null));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache, ["source-a", "source-b"]);

        var first = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", ["source-a", "source-b"], 1, null),
            CancellationToken.None);
        Assert.IsNotNull(first.NextCursor);

        cache.Compact(1.0); // 模拟结果池缓存被回收

        var second = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", ["source-a", "source-b"], 1, first.NextCursor),
            CancellationToken.None);

        // 失效游标按"没有更多"收尾，而不是 400 让客户端重试同一个游标。
        Assert.AreEqual(0, second.Items.Count);
        Assert.IsNull(second.NextCursor);
    }

    [TestMethod]
    public async Task SearchDegradesOnlyTheFailingBatch()
    {
        var sources = Enumerable.Range(0, 10).Select(index => $"source-{index}").ToArray();
        var gateway = new FakeGateway(query =>
        {
            if (query.Sources.Count == 8)
            {
                throw new OnlineMusicGatewayException(
                    OnlineMusicGatewayFailure.Timeout,
                    "go-music-dl sidecar request timed out.");
            }
            return new OnlineMusicSearchResponse(
                query.Sources.Select(source => Track(source, "1", source)).ToArray(),
                false,
                [],
                null);
        });
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache, sources);

        var result = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", sources, 20, null),
            CancellationToken.None);

        Assert.AreEqual(2, result.Items.Count);
        Assert.IsTrue(result.Partial);
        Assert.AreEqual(8, result.Warnings.Count);
    }

    [TestMethod]
    public async Task SearchDrainsEverySidecarPageOfABatch()
    {
        // sidecar 一页最多 50 条；一批来源的真实结果池更大时，必须顺着它的游标取完，
        // 否则第二个 50 条起的结果会被静默丢掉，搜索依旧显得"很少"。
        var gateway = new FakeGateway(query => query.Cursor is null
            ? new OnlineMusicSearchResponse(
                Enumerable.Range(0, 50).Select(index => Track(query.Sources[0], $"a{index}", "A")).ToArray(),
                false,
                [],
                "cursor-2")
            : new OnlineMusicSearchResponse(
                Enumerable.Range(0, 20).Select(index => Track(query.Sources[0], $"b{index}", "B")).ToArray(),
                false,
                [],
                null));
        using var cache = new MemoryCache(new MemoryCacheOptions());
        var service = CreateService(gateway, cache, ["source-a"]);

        var result = await service.SearchAsync(
            new OnlineMusicSearchQuery("Song", ["source-a"], 100, null),
            CancellationToken.None);

        Assert.AreEqual(2, gateway.CallCount);
        Assert.AreEqual(70, result.Items.Count);
    }

    private static OnlineMusicTrackResponse Track(string provider, string trackId, string title) =>
        new(provider, trackId, title, ["Artist"], "Album", 1000, null, true, ["playback"]);

    private static OnlineMusicSearchService CreateService(
        IOnlineMusicGateway gateway,
        IMemoryCache cache,
        IReadOnlyList<string>? allowedSources = null) => new(
            gateway,
            cache,
            Options.Create(new OnlineMusicOptions
            {
                Enabled = true,
                AllowedSources = allowedSources ?? ["source-a", "source-b"],
                SearchCacheSeconds = 60,
                MaxResults = 50
            }));

    private sealed class FakeGateway(
        Func<OnlineMusicSearchQuery, OnlineMusicSearchResponse> respond) : IOnlineMusicGateway
    {
        public int CallCount { get; private set; }

        public List<IReadOnlyList<string>> Batches { get; } = [];

        public Task<OnlineMusicSearchResponse> SearchAsync(
            OnlineMusicSearchQuery query,
            CancellationToken cancellationToken)
        {
            CallCount++;
            Batches.Add(query.Sources);
            return Task.FromResult(respond(query));
        }

        public Task<OnlineMusicResolvedStream> ResolveAsync(
            string source,
            string trackId,
            CancellationToken cancellationToken) => throw new NotSupportedException();

        public Task<OnlineMusicStreamResponse> OpenStreamAsync(
            string streamRef,
            string? range,
            CancellationToken cancellationToken) => throw new NotSupportedException();

        public Task<OnlineMusicLyricsAsset> GetLyricsAsync(
            string source,
            string trackId,
            CancellationToken cancellationToken) => throw new NotSupportedException();

        public Task<OnlineMusicArtworkAsset> GetArtworkAsync(
            string source,
            string trackId,
            CancellationToken cancellationToken) => throw new NotSupportedException();
    }
}
