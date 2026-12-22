# PMS v0.6.0 · Windows x64

## 在 DeepSeek Harness 里开始

安装 [DeepSeek Harness Windows 桌面版](https://www.deepseek.com/harness/)。如果已经安装，直接在聊天里发下面这一句。

> 请按 https://github.com/ew-wlee/Persistent-Memory-System 的 README，帮我下载并打开 v0.6.0 的 PMS 安装向导。存储、授权和验证由我自己来做。

仓库为私有。客户端需要能访问仓库，并获准启动本机程序。仓库根目录的 `install.ps1` 使用已登录的 GitHub CLI 获取指定发行资产并核对 SHA-256。收到权限提示时先核对来源。不要向模型提供 GitHub 令牌或 API 密钥。

**如果无法直接安装**，在已登录且有权限的浏览器打开 [v0.6.0 预发行页](https://github.com/ew-wlee/Persistent-Memory-System/releases/tag/v0.6.0)。下载并双击 **PMS-Setup-0.6.0-win-x64.exe**。不需要下载源码或 ZIP。安装包未签名，发现来源不明或校验不符请停止。使用 Windows x64、.NET Framework 4.8 和 [Microsoft VC++ x64 运行库](https://learn.microsoft.com/cpp/windows/latest-supported-vc-redist)。已包含本地模型，不需要另装 Python、Node 或 PowerShell 7。

## 只做一次的设置

1. 确认安装到当前 Windows 账户。以后从开始菜单打开 **PMS 个人记忆**。
2. 如果看到 **已找到你的记忆库**，确认路径后直接复用。无需导出、搬库或重建索引。也可以用 **选择新库位置** 建一个独立空库，不影响旧库。
3. 选择手动添加或打开 PMS 时提醒补充，设置默认授权期限和软件版本入口，点 **保存并继续**。向导不会监听聊天、自动导入历史或静默升级。
4. 若是空库，点 **＋ 添加记忆**，输入项目名和一条不敏感的决定，如“周日的花艺课因下雨改到玻璃温室”，点 **保存到本机**。已有合适记录时跳过。只在本机保存不等于共享。
5. 选 **DeepSeek Harness**，勾选愿意交给模型的条目。第一次建议只选一条、期限 2 小时。点 **确认只读授权**，核对完整正文后点 **允许共享**。授权期间该客户端其他会话也可能读取所选内容，云端提供方可能保留工具结果。

## 第一次提问

点 **打开 DeepSeek Harness**。向导会调用桌面版自带的 [Web 入口](https://github.com/deepseek-ai/deepseek-harness/blob/master/apps/cli/reference/README.md)，用独立配置打开本机浏览器页面。保留启动窗口，无需输入命令。平常双击的桌面图标不加载这份授权。浏览器未打开时，使用启动窗口里的本机链接，不要分享该链接。

第一次可能需要在 [设置 → 模型](https://github.com/deepseek-ai/deepseek-harness/blob/master/docs/user/guide/providers.zh.md) 单独配置模型。只在客户端设置中填写凭据，模型调用可能计费。新建对话，按你选中的内容提问。用上面的花艺课举例：

> 请查一下 PMS，周日的花艺课改到哪里了？为什么改？没有依据就说不知道。

若提示确认工具，仅批准本次需要的 PMS 只读工具。回到 PMS 点 **刷新**，对照最新查询的时间、工具名、返回条数和聊天里的实际回答。仅发现工具不代表查过记忆，返回了记录也不保证答案正确。

若要测试 AI 是否会自行查阅，请在明确提示前先开干净会话，直接提出工作任务，不提 PMS，也不提供源文件或历史对话。真实体验与效果由你判断。

## 下次使用、换客户端和停止共享

- 在有效期内直接从 **PMS 个人记忆 → 打开 DeepSeek Harness** 进入。结束时关掉浏览器页和专用启动窗口。关闭窗口不会撤销授权。
- 同一台电脑换到 Codex，只需打开 PMS，选择 **Codex**，独立勾选和确认，再完全退出并重开 Codex。向导写入用户配置中的 PMS 条目，保留其他服务，遇到同名自定义项会停止。原库仍在本机。
- 需要停止时选对应客户端，点 **撤销授权**。变更共享范围或新增记忆后，撤销旧授权、重新勾选并重启相应客户端。到期后重新授权。撤权阻止后续读取，无法收回已发出的内容。
- 如果出现路径选择窗口，请定位到官方安装目录下的 `resources\runtime\cli\bin\dsh.cmd`。如果没有，检查桌面版安装。不要选择他人提供的启动脚本。
- 数据默认在 `%LOCALAPPDATA%\PMS\database\memory.sqlite3`。存储位置偏好只对向导生效，CLI 使用自选库时仍需指定 `--db`。配置、授权和独立 Web 环境分别在 PMS 目录的 `preferences.json`、`connections`、`Harness`。授权和客户端配置含明文令牌。请保护本机账户，勿上传这些文件。更换数据库不会自动撤销原授权。
- 卸载前先逐一撤权，退出客户端，确认已备份要保留的库。可移除开始菜单里的 PMS 快捷方式及 `%LOCALAPPDATA%\PMS\apps` 中对应版本的程序目录。其余数据与聊天副本由你单独管理，勿直接删除整个 PMS 目录。
