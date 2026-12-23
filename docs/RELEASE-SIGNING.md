# BattBar 签名与权限持久化指南

## 1. 为什么 ad-hoc 签名 (`-`) 会导致每次重新构建都丢权限？

macOS 的 TCC（Transparency, Consent, and Control，例如「输入监控」`ListenEvent`）通过应用的 **Designated Requirement（DR）** 来识别应用身份：

- **ad-hoc 签名（`codesign --sign -`）**：没有证书身份，DR 会退化为具体二进制的 **`cdhash H"..."`**。每次重新编译哪怕只改了一行注释，`cdhash` 都会变化，macOS 会认为这是一个“全新的未知应用”，导致用户必须反复去系统设置里重新授权。
- **固定证书签名（本地自签 / Developer ID）**：DR 绑定到固定的证书指纹（`certificate leaf = H"..."`）或团队 ID（`subject.OU`）以及 `CFBundleIdentifier`（`com.battbar.app`）。后续重新构建、更新或覆盖安装时，TCC 权限会自动保留，不会再弹窗要求重新授权。

## 2. 本地开发签名工作流（`BattBar Local Dev`）

只需执行一次：

```bash
bash scripts/setup-dev-cert.sh
```

脚本会：
1. 在 `~/Library/Keychains/login.keychain-db` 中生成一个 10 年期自签代码签名证书 `CN=BattBar Local Dev`（若已存在则幂等跳过，不会覆盖旧证书或破坏现有 TCC 授权）。
2. 如 macOS 尚未信任该证书，按终端提示在「钥匙串访问」中完成一次手动信任：
   - 打开 **钥匙串访问** → **登录** → **我的证书**
   - 双击 **`BattBar Local Dev`**
   - 展开 **信任** → 将 **代码签名** 设为 **始终信任**
   - 关闭窗口并输入登录密码保存

之后每次运行：

```bash
bash scripts/build-app.sh
# 或同时安装到 /Applications 并注册 LaunchServices：
bash scripts/build-app.sh --install
```

`scripts/build-app.sh` 会按以下优先级自动选择签名身份：
1. 显式环境变量 `$BATTBAR_SIGN_IDENTITY`
2. 钥匙串中首个有效的 `Developer ID Application` 证书
3. 本地固定证书 `BattBar Local Dev`（使用 `--force --timestamp=none`）
4. 仅在以上均不存在时回退到 ad-hoc `-` 并打印提示

构建结束后会打印 `codesign -dr - dist/BattBar.app`，确认 DR 稳定为 `certificate leaf = H"..."` 或 `subject.OU`。

## 3. 正式对外发布工作流（Developer ID + 公证）

为了让终端用户在版本更新时**永远不丢失权限**且免受 Gatekeeper 拦截，正式发布应使用 Apple Developer Program 证书：

1. **固定应用标识与安装位置**
   - `CFBundleIdentifier` 保持固定：`com.battbar.app`
   - 默认推荐安装在 `/Applications/BattBar.app`

2. **使用 Developer ID Application 证书签名**
   ```bash
   export BATTBAR_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
   bash scripts/build-app.sh
   ```
   脚本会自动启用 Hardened Runtime 与安全时间戳：`--force --options runtime --timestamp`。

3. **打包、公证（Notarize）并装订（Staple）**
   ```bash
   ditto -c -k --keepParent dist/BattBar.app dist/BattBar.zip
   xcrun notarytool submit dist/BattBar.zip \
     --keychain-profile "AC_PASSWORD" \
     --wait
   xcrun stapler staple dist/BattBar.app
   ```

4. **验证分发产物**
   ```bash
   codesign -vvv --deep --strict dist/BattBar.app
   spctl -a -vv dist/BattBar.app
   ```

5. **后续自动更新（V1.5 规划）**
   - 接入 Sparkle 自动更新框架，使用同一 `Developer ID Application` 证书签名发布，并保持 `com.battbar.app` 不变，用户升级后可直接保留原有输入监控与蓝牙权限。
