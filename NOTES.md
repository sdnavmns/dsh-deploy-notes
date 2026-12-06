# dsh（DeepSeek Harness）部署笔记

把 `@deepseek-ai/dsh` 的 Web UI 部署到自己的域名上，对外提供服务。

> 本文只记录流程与踩过的坑，不含任何真实密钥、token、密码。出现凭证的地方一律用占位符。

## dsh 是什么

DeepSeek 官方的 Harness：一个带 Web UI 的 agent 运行环境，可以在里面下发任务、
让模型调用工具完成开发工作。Web UI 默认监听本地端口，需要自己在前面加一层
反向代理/鉴权才能安全地挂到公网。

## 安装

```bash
npm install -g @deepseek-ai/dsh
# 或按官方文档用 npx / 指定版本安装
dsh --version
```

- 建议固定版本号安装（例如 `0.2.1-rc.2`），升级前先在本地验一遍。
- 首次启动会生成一个一次性的 bootstrap token（见下），每次启动都可能变，
  不要把它写死在任何配置里。

## 启动方式

```bash
dsh web --port 3080 --host 127.0.0.1
```

- 只绑 `127.0.0.1`，不要直接绑 `0.0.0.0` 对外暴露。
- 用一个 launcher 脚本同时拉起 dsh 与前面的鉴权代理，dsh 崩溃时自动重启。

## 鉴权代理（必须做）

dsh 自身没有“账号密码登录页”这种面向浏览器的鉴权，不能直接挂公网。
做法是在 dsh 前面放一个自写的鉴权代理（例如 Bun / Node 写的小服务）：

```
浏览器 ──HTTPS──> Cloudflare Tunnel ──> 鉴权代理 (127.0.0.1:8092) ──> dsh (127.0.0.1:3080)
```

代理要做四件事：

1. **页面登录**：未登录访问先跳 `/login`，账号密码校验通过后发 HMAC 签名的
   session cookie（有效期如 30 天）；密码只存 bcrypt 哈希，不记原文；
   输错 5 次锁 5 分钟。
2. **API 密钥鉴权**：脚本/程序访问时认请求头 `X-Bridge-Key: <密钥>`，密钥存文件、
   600 权限，不进仓库。
3. **bootstrap token 自动处理**：dsh 每次启动的 bootstrap token 都不一样，
   代理启动时从 dsh 的日志/输出里抓取当前 token，并在转发时自动带上，
   使用者不用每次手动去翻 token。
4. **Host 原样转发**：把浏览器请求的 `Host` 原样传给 dsh（WebSocket 的 `Origin`
   也一样），不要改写。dsh 的 `/api` 有 browser-trust 检查，要求 Host 与
   Origin 是同一个 authority，改写了就会 403。

## 白屏教训：gzip 惹的祸（重点）

部署后曾出现“curl 全绿、浏览器白屏”的故障，根因是代理转发时处理压缩不当：

- 代理向上游请求时没有去掉 `accept-encoding`，上游返回了 gzip/br 压缩体；
- 代理向下游转发时又保留了原 `content-encoding` / `content-length` 头，
  浏览器按这些头解码失败，页面空白，且不报明显错误。

修法（缺一不可）：

- **向上游删 `accept-encoding`**：让上游返回未压缩的明文；
- **向下游删 `content-encoding` 与 `content-length`**：别让浏览器按错误的头解码。

验证方法：

- `curl --compressed <地址>`（或直接用浏览器）访问，确认页面正常渲染；
- 普通 `curl` 不解压缩，看不到这类问题——**curl 全绿不等于浏览器可用**。

补充教训：坏响应还可能被 Cloudflare 缓存数小时，清掉的办法是到 Cloudflare 后台
Purge Everything + 浏览器强刷；如果 API token 没有 Cache Purge 权限，只能手动在后台操作。

## 使用 dsh

1. 浏览器打开域名，登录后进 Web UI。
2. 选工作区（workspace）。
3. 在 dsh 设置里填 DeepSeek API Key（OpenAI-compatible 地址与 Key）。
4. 下发第一条任务，确认模型能正常跑通。

## 排障表

| 现象 | 可能原因 | 处理 |
| --- | --- | --- |
| 打开是白屏，curl 却正常 | 代理压缩头转发问题（见上） | 删上游 `accept-encoding`、删下游 `content-encoding` / `content-length`；用浏览器或 `curl --compressed` 复验 |
| `/api` 报 403 | Host / Origin 被代理改写 | 代理原样保留浏览器请求的 Host 与 WS Origin |
| 每次启动都要重新找 token | bootstrap token 每次启动都变 | 代理启动时自动从 dsh 日志抓取当前 token |
| 登录后又被踢回登录页 | session cookie 未带上 / 签名密钥变了 | 检查 cookie 的域名与 Secure 属性；重启代理会换签名密钥时注意 |
| 页面能开但任务跑不起来 | DeepSeek API Key 没填或填错 | 在 dsh UI 设置里重填 Key，先跑一条最小任务验证 |
| 改了配置/修了代理仍是旧页面 | Cloudflare 缓存了坏响应 | 后台 Purge Everything + 浏览器强刷 |
| 服务内存吃紧 | dsh + 代理 + 隧道全栈常驻 | 内存紧张时留意总占用，重负载前先看剩余内存 |

## 安全提醒

- DeepSeek API Key、bootstrap token、代理的桥接密钥、登录密码一律不进仓库。
- dsh 只绑 `127.0.0.1`，对外一律走隧道 + 鉴权代理。
- 面向浏览器的服务，交付标准是“从自己浏览器看端到端可用”，curl 通过不算数。

## 排障补充：隧道打不开时先分层定位

页面打不开时，别先动 dsh 配置，按链路从外到内逐段查，缩小范围：

1. **先看隧道本身**：Cloudflare 侧确认 tunnel 状态是 Active、DNS 记录指向该隧道；
   隧道挂了，浏览器一般是 1033 或直接连不上，与 dsh 无关。
2. **再看鉴权代理**：隧道通但返回 502/503 时，检查代理进程是否在跑、监听端口是否一致
   （如 127.0.0.1:8092）；代理挂了，请求到不了 dsh。
3. **最后看 dsh**：代理正常但页面异常时，确认 dsh 进程在跑、监听 127.0.0.1:3080，
   并看启动日志里有没有报错；重启 dsh 会换 bootstrap token，代理要重新抓取。
4. **每改一步只改一处**，改完用浏览器（或 `curl --compressed`）复验一次再动下一步，
   避免多处改动互相掩盖问题。
