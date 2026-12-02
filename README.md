# DeepSeek Harness（dsh）部署笔记

一份把 DeepSeek Harness（dsh）Web UI 部署到自己子域名的实操笔记。

## 这份笔记覆盖什么

- 安装：本地装 dsh，dsh Web 监听本地端口，前面再挂一个鉴权代理。
- 鉴权代理：代理复用页面账号登录，自动处理 dsh 每次启动的 bootstrap token，不用每次手动去翻 token。
- 挂域名：走同一条 Cloudflare Tunnel，把 dsh 挂到自己的子域名上。
- 白屏教训：代理转发 gzip / br 响应时，保留了原 `content-encoding` 头会导致白屏；修法是向上游去掉 `accept-encoding`、向下游去掉 `content-encoding` 与 `content-length`，要用浏览器或 `curl --compressed` 验，普通 curl 验不出来。
- `/api` 403 教训：dsh 的 browser-trust 检查要求 Host 与 Origin 是同一方，代理要原样保留浏览器请求的 Host。

## 后续

- `NOTES.md`（下一步补充）：安装步骤、鉴权代理的关键行为、故障对照表。
- `scripts/check-dsh.sh`（再下一步补充）：简单的验活脚本。

## 提醒

- 本仓库不含任何真实密钥、token、密码。DeepSeek API Key 在 dsh 界面里自己填，不要提交到 Git。
