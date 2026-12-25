# 115 官方归档

**状态截至 2026-12-24**　客户端与替换式测试服务已实现。缺少获批应用、AppID、真实账号授权和指定目录。真实设备扫码、上传、续传、取回闭环均未验收。没有内置账号、AppSecret、WebDAV 或代理服务器。

## 接入配置

按[入驻说明](https://115.com/115115/T853224.html)完成个人或企业认证，创建应用，说明 iOS 剪藏、单向版本归档和取回用途，申请对应目录、上传、续传、文件查询、下载等接口。以实际批准范围为准。仅在不提交的 Config/Local.xcconfig 中设置 DRIVE_APP_ID。用开发团队配置主应用和扩展的 App Group，以及真机签名。

本次从[开放文档](https://open.115.com/doc/)的[官方索引](https://open.115.com/doc/search-index.json)定位原始 Markdown，核对设备授权、刷新、目录、上传调度、凭证、续传、下载与错误码。文档会更新，正式联调前再核对。

## 授权路径

- [设备码](https://open.115.com/doc/115开放平台/接入指南/接入授权/手机扫码授权PKCE模式/获取设备码和二维码内容.md?raw=true)使用 passportapi.115.com 下 POST /open/authDeviceCode，发送 client_id、随机 verifier 的 SHA-256 无填充 Base64URL 挑战与 code_challenge_method=sha256。只以返回的 qrcode 生成二维码。
- [长轮询](https://open.115.com/doc/115开放平台/接入指南/接入授权/手机扫码授权PKCE模式/轮询二维码状态.md?raw=true)向 qrcodeapi.115.com 的 GET /get/status/ 发送同一次 uid、time、sign。state=0 终止，state=1 时 status=1 等待确认，status=2 才换取令牌。超时可再轮询。客户端设五分钟等待预算，非官方二维码寿命。取消会停止本次授权，未假设 URL Scheme、相册扫码或同机跳转。
- [交换](https://open.115.com/doc/115开放平台/接入指南/接入授权/手机扫码授权PKCE模式/获取access_token.md?raw=true)用同一次 uid 和 code_verifier 请求 POST /open/deviceCodeToToken。设备挑战与本地会话绑定。两枚令牌和失效时间放同一条仅本机解锁可用的 Keychain 记录。移除本机凭据不会撤销 115 端的授权。
- [刷新](https://open.115.com/doc/115开放平台/接入指南/接入授权/刷新access_token.md?raw=true)按 expires_in 计算有效期，提前 90 秒刷新。刷新凭据按初始授权起一年记录，轮换不延长。POST /open/refreshToken 只发 refresh_token。actor 中共享一个刷新任务，持久记录最近尝试，60 秒内不重复发起。40140125/26 先看最新的一对凭据，必要时刷新并仅重发一次。40140116/19/20/37 清除记录并重新授权，其他错误保留任务。网络中断导致服务端轮换成功但客户端没有拿到新值时，可能需要重新授权。
- 真实同机操作须记录 115 客户端版本、系统版本、二维码如何在同机被识别、确认及回到应用后的状态。只展示二维码或用第二台设备扫码都不能代替同机验证。

## 任务归属和重新授权

每次授权生成独立的本地随机标识，和 Keychain 中的令牌对一同轮换保存。排队前后与重试时核对授权标识，网络请求在同一任务范围中复查。普通刷新仍可续传，重新扫码会产生新标识。即使重新扫的是同一账号，也需重新确认目录并从资料库发起新任务。这样不需要额外读取账号资料。旧任务不自动转移。主动浏览远端目录的取回入口仍可用于已完成的归档。

任务页取回时还要对照发送前本机保留的 ZIP 摘要。完成独立资料区和本机导入验证后回收队列的压缩包副本，后续仍可用本机完成标记再次核验。没有自动清理尚未核验的副本。

多选确认后逐份准备，再串行提交。按本机授权标识、目录、快照及已校验 manifest.json 的 SHA-256 匹配已有任务，避免仅因 ZIP 时间戳变化创建副本。修改个人笔记、附件或切换授权会另建任务。旧记录缺少散列时不推断相同。这个判断依据本机队列历史，云端文件已被外部删除时，可从阅读页重新单篇上传。首个错误停止本批，已持久化任务在任务页手动继续，尚未准备的条目需要重新选择。不会自动重试已暂停的任务。真实 115 验收仍待配置。

## 归档协议

业务端点前缀为 https://proapi.115.com/open/ 。使用 Bearer 令牌。GET ufile/files 分页浏览当前目录，POST folder/add 创建目录，POST ufile/downurl 以 pick_code 取回下载地址。仅接受 HTTPS，不把 API Bearer 传给下载或 OSS 地址。当前限制自动重定向，需确认真实下载链兼容性。

1. 用户选择根目录或使用 ID 0。生成任务 UUID，冻结含正文、评论、附件和清单的 ClipFlow.zip，写入本机任务目录。远端目录为 ClipFlow-任务UUID。每次重试先按文件名、上传完成状态、大小和 SHA-1 查询。匹配则跳过，冲突停止。
2. 按[上传流程](https://open.115.com/doc/115开放平台/API列表/文件管理/文件上传/上传流程.md?raw=true)和[初始化](https://open.115.com/doc/115开放平台/API列表/文件管理/文件上传/文件上传.md?raw=true) POST upload/init。发送目标 U_1_目录ID、fileid、前 128 KiB 的 preid、文件名、大小与能力标志。必要时按 sign_check 包含两端的区间计算 SHA-1。status=2 秒传后仍需重查，status=1 进入对象传输。
3. GET [upload/get_token](https://open.115.com/doc/115开放平台/API列表/文件管理/文件上传/获取上传凭证.md?raw=true) 取临时凭据，直接使用调度返回的完整 HTTPS endpoint。主机不再加 bucket，限制为 115.com 子域。按[阿里云 OSS 头部签名](https://help.aliyun.com/zh/oss/developer-reference/include-signatures-in-the-authorization-header/)实现 REST 签名，回调参数在 PUT 或完成分片时传递。115 的 V2 调度标记与 OSS 签名版本分别处理。一次只运行一项上传，用户限速参数换算为 bit/s 发送。真实环境对签名版本、回调形态和速率限制的接受情况需验收。
4. 8 MiB 以内普通 PUT，更大分片。任务记录 pick_code、bucket、object、UploadId、分片序号、ETag 和进度，不保存临时访问密钥。重启、暂停或中断后调用 POST [upload/resume](https://open.115.com/doc/115开放平台/API列表/文件管理/文件上传/断点续传.md?raw=true)，重新取得端点、回调与凭据。对象改变则重开分片。当前依赖已落盘 ETag，未做远端 ListParts 对账。过期会话、OSS 远端清理、传输中凭据到期与实际限流仍需压测。暂停会取消当前请求并保留续传点，未实现远端 AbortMultipartUpload。
5. 压缩包远端复核后才发送 complete.json。两者均已确认才显示云端提交。采集缺失见包内清单，没有自动双向同步。
6. 任务页取回或在其他设备浏览到归档目录后选择导入。复核标记、压缩包 SHA-256、内部清单及附件，创建独立临时库，重新读取，再导入当前资料区。重复导入保留已有笔记。任务页发起的验证单独记录状态。

## 真机验收单

使用获准测试账号和专用空目录。在小文件与超过 8 MiB 的真实自有附件上分别测试。记录目录 ID、任务 ID、文件大小和摘要，网络断开后重新启动，确认只提交一次完成标记。在另一资料区取回、对照清单、附件顺序和评论关系。撤销后验证任务留存，切换账号前确认目标目录与任务归属，不继续旧账号队列。不得提交令牌、二维码、带临时凭据的 URL 或私人样本。
