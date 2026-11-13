# 在线音乐来源扩充调研

本文记录 2026-11-13 对"在线搜索内容太少"的排查结论：现有链路到底支持哪些来源、哪些实测可用、登录能否换来更多结果、以及把它们同时接进来的方式。

结论只涉及技术联调状态。能否进入**生产**白名单仍由 [`online_music_release_review.md`](online_music_release_review.md) 的逐来源审批决定，两者不能互相替代。

## 1. 结论摘要

1. **不需要再接第三方聚合服务。** 现有 sidecar（`go-music-dl` + 其依赖 `music-lib`）已经内置 12 个来源，其中 8 个实测可搜且可播；线上只是没有全部启用。
2. **"结果少"的主因是来源没开够，不是没登录。** 每个上游搜索接口只返回固定一页（常见 10 首，部分 20 首），登录不会让这一页变长。
3. **唯一值得新增的来源是 Spotify。** 上游 `go-music-dl` v1.1.5 已经接入，`music-lib` 也带完整 provider，搜索走匿名 Web Player、不需要凭据；本仓库固定的 sidecar 子模块版本（v1.1.3-6）还没有它。要接就得先升子模块。
4. **8 个来源一次搜索已经够用，但后端此前有 8 个来源的硬上限**，现在已改为"按 8 个一批并发拉取 → 顺着 sidecar 游标取完 → 合并成结果池 → 后端自己分页"。

## 2. 各来源实测（本机 sidecar 直测）

测试方式：`music-dl integration` 以 `127.0.0.1:18081` 启动，对每个来源单独发一次 `POST /integration/v1/search`，`limit=50`，统计返回条数与 `playable` 数。

| 来源 ID | 平台 | 稻香 | 晴天 | Shape of You | Taylor Swift | 结论 |
| --- | --- | --- | --- | --- | --- | --- |
| `netease` | 网易云音乐 | 9 | 7 | 5 | 1 | 可用，中文强、英文弱 |
| `qq` | QQ 音乐 | 6 | 3 | 7 | 0 | 可用，条数偏少 |
| `kugou` | 酷狗音乐 | 10 | 10 | 10 | 10 | 最稳定 |
| `kuwo` | 酷我音乐 | 2 | 5 | 4 | 8 | 可用，条数偏少 |
| `migu` | 咪咕音乐 | 20 | 20 | 20 | 20 | 条数最多，但会员/版权曲目不可播（可播 18/17/8/0） |
| `bilibili` | Bilibili | 18 | 17 | 20 | 20 | 可用，全部可播，适合补足冷门/翻唱 |
| `joox` | JOOX | 13 | 13 | 26 | 36 | 可用，英文曲库明显强于国内平台 |
| `fivesing` | 5sing | 10 | 10 | 10 | 10 | 可用，全部可播，翻唱/古风为主 |
| `qianqian` | 千千音乐 | 0 | 4 | 1 | 1 | 弱，可搜但结果少 |
| `jamendo` | Jamendo (CC) | 0 | 1 | 20 | 20 | 只有英文/CC 曲库，中文查询基本为空 |
| `soda` | 汽水音乐 | 20（0 可播） | — | — | — | **不配 Cookie/签名时全部不可播**，只能当"看得到播不了" |
| `apple` | Apple Music | 0（`upstream_error`） | 0 | 0 | 0 | 当前不可用，接口直接报错 |

补充观察：

- **高频重复搜索会被上游限流。** 同一来源在短时间内被连续打十几次后，`kugou`/`qq`/`joox` 的返回会从 10+ 骤降到 0~1，且不带任何来源级警告——看起来就像"这个源没内容"。后端 60 秒的结果池缓存能挡掉一部分，但排查时不要拿客户端当探测工具。
- **`soda` 的不可播是设计使然。** 会员整曲需要 Cookie + 本机签名器（或远程签名服务），都缺省时修回公开试听片段；而 `playable` 由 `!IsInvalid && !IsVIP && 有下载函数` 决定，所以整批都是 `false`。
- **`apple` 的失败是结构性的。** 上游只提供 30 秒 preview，完整曲目需要 gamdl 解密，当前固定版本里直接 `upstream_error`。

## 3. 登录 / Cookie 到底影响什么

登录（Cookie）**不改变搜索条数**，因为条数被写死在 provider 的请求参数里：

| 来源 | 单页上限 | 代码位置 |
| --- | --- | --- |
| `netease` | 10（`cloudSearch(keyword, 1, 10)`） | `music-lib/netease/song.go` |
| `qq` | 10（`p=1&n=10`） | `music-lib/qq/song.go` |
| `kuwo` | 10（`pn=0&rn=10`） | `music-lib/kuwo/song.go` |
| `migu` | 10（`pageNo=1&pageSize=10`） | `music-lib/migu/song.go` |
| `qianqian` | 10 | `music-lib/qianqian/song.go` |
| `bilibili` | 20（`page_size=20`） | `music-lib/bilibili/song.go` |
| `soda` | 20（`sodaAndroidSearchPageSize`） | `music-lib/soda/song.go` |

Cookie 真正买到的是这几类能力（据上游 README 与实际实现）：

| 能力 | 需要 Cookie 的来源 |
| --- | --- |
| 会员/VIP 曲目可播、更高音质（FLAC） | `netease`、`qq`、`kugou`、`soda` |
| 受限资源下载 | `qq`（下载必须有效 Cookie）、`soda`（Cookie + 签名） |
| 个人歌单 / 收藏 / 喜欢 | `netease`、`qq`、`kugou`、`soda`（Bilibili 支持扫码登录） |
| 汽水会员整曲 | `soda` + 本机签名器（`QISHUI_CLIENT_DIR`）或远程签名服务 |

**集成模式下的 Cookie 现状：**

- 集成服务启动时会 `core.CM.Load()`，从 `data/settings.db` 的 `cookie_entries(source, value)` 读入 Cookie。
- 但集成模式**不暴露** Cookie 管理接口（README 明确说明该模式不提供 Cookie 管理），所以只能通过 Web UI 配一次再把 `settings.db` 放进 sidecar 数据卷，或直接把行写进该表。
- Cookie 只在启动时加载：**填完必须重启 sidecar 容器**才生效。
- 也因此，`soda` 在"未配置签名器"的服务器上基本没有价值，不建议为了凑条数把它放白名单。

## 4. 已实现的接入方式

后端从"把客户端给的来源列表原样转发给 sidecar"改为服务层聚合：

```text
客户端 sources（可空 → 白名单）
        ↓
按 8 个一批切分（sidecar 单次上限）
        ↓  并发
每批：首屏 limit=50；若还有 nextCursor 就继续取（最多 4 页 / 200 条）
        ↓
按来源交错合并 + (provider, trackId) 去重 → 结果池（≤200 条）
        ↓  缓存 60 秒（按 query + sources）
服务自己的 nextCursor 分页（翻页只读缓存，不回源）
```

关键点：

- **sidecar 的游标不能透传给客户端。** 它绑定"关键词 + 那一批来源"，透传会让翻页跳到另一组来源上。
- **必须顺应游标取完一批。** sidecar 单页 50 条，一批 8 个来源的真实结果池通常 60~90 条；只取首页会静默丢掉后面几十条。sidecar 的游标请求读的是它自己的结果页缓存，不会重新打上游，所以取完几乎不增加上游压力。
- **单批失败只降级成该批来源的警告**（`partial: true`）；全部批次都失败才抛错，并保留"熔断 > 超时 > 不可用"的优先级。

接口上限同步放宽：`sources` 最多 16 个（防御性上限），白名单本身由 `OnlineMusic:AllowedSources` 决定。配置槽位在三个 compose 模板与 `.env.example` 中扩到 10 个。

## 5. 想要更多来源：Spotify 接入路径（未执行）

上游 `go-music-dl` 自 v1.1.5 起支持 Spotify：

- `music-lib` 新增 `spotify/` provider（`song.go`、`playlist.go`、`album.go`、`web_player.go`、`toplist.go` 等）。
- 搜索走匿名 Web Player，**不需要 Client ID/Secret**；官方 API 只在配置了凭据时优先使用。
- 官方 API 只给 30 秒 preview，完整曲目同样不可得；个人歌单仍需 OAuth。

本仓库的 sidecar 是固定版本的子模块（`go-music-dl`，v1.1.3-6），`go.mod` 固定 `music-lib v1.1.1-0.20261018010056`，**没有 spotify provider**，`core.GetAllSourceNames()` 里也没有 `spotify`。

接入步骤（需要在子模块里做，属于独立变更）：

1. `git -C go-music-dl fetch upstream && merge upstream/main`（或 cherry-pick Spotify 相关提交），把 `music-lib` 升到 v1.1.5 对应版本。
2. 在 `core/service.go` 的 `GetAllSourceNames` / `GetSearchFunc` / 下载 / 歌词 / 解析分支补 `spotify`。
3. 合并时保护私有集成代码（`internal/integrationapi/`）：搜索响应的字段契约、`maximumSourceCount`、错误码都依赖它。
4. 本地跑 `go build` 与私有单测，再验证一次 `integration` 模式的真实搜索/播放。
5. 重新构建 sidecar 镜像；按 AGPL 门禁归档上游 commit、fork commit、镜像 digest 与对应源码地址。
6. 复核通过后才把 `spotify` 加入 `OnlineMusic:AllowedSources`。

在完成上述步骤之前，把 `spotify` 写进白名单只会让 sidecar 返回 `unsupported_source` 警告。

## 6. 其他候选来源的评估

| 候选 | 结论 |
| --- | --- |
| Meting API（`metowolf/Meting`、`HuiDreamer/Meting`） | 来源集合是 `netease/tencent/kugou/kuwo/migu/xiami` 等老平台，是现有能力的子集，且多了"再套一层聚合"的运维成本 |
| MusicFree 插件体系 | 来源多（含抖音、播客类），但插件是 JS 运行时，接入需要引入一整套插件宿主与沙箱，与本项目"私有 sidecar + 规范来源 ID"的契约冲突 |
| `go-music-api`（同作者的 HTTP 封装） | 底层同样是 `music-lib`，来源集合完全一致，没有新增平台 |
| bedrock-api / Lavalink 类 | 面向 Spotify/SoundCloud/Deezer 等海外平台，需要官方凭据与 DRM 处理，且与国内曲库无关 |
| 直接对接 Spotify/Deezer 官方 API | 只能拿 30 秒 preview；完整音频需要 DRM 解密，不适合当前 BFF 契约 |

因此"再接一个聚合器"不值得做，真正能扩大曲库的只有 Spotify（走现有 sidecar 升级）。

## 7. 运维注意

- 白名单顺序即交错合并顺序；把命中率高的来源放前面，首页观感更好。
- `partial: true` 表示部分来源失败，客户端应提示"部分来源暂不可用"而不是"搜索失败"。
- 结果池缓存 60 秒：同一关键词在 1 分钟内重复搜索不会回源，也顺带减轻上游限流。
- 需要"搜得到更多"时，优先检查 `OnlineMusic:AllowedSources` 是否只开了少数几个来源，而不是让用户去登录。
