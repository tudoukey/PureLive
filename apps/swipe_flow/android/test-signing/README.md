# Fixed test signing (test-only)

`swipeflow-test.jks` is a dedicated, public test keystore committed to this
repository on purpose. It exists so every GitHub Actions test build carries
the same signature and can be installed over the previous test build.
Previously, builds without the owner's release key fell back to the Android
debug key, which each CI runner generates fresh, so every build had a
different signature and upgrades failed with a signature conflict.

- Alias: `swipeflow-test`
- Store password: `swipeflow-test`
- Key password: `swipeflow-test`
- Certificate SHA-256:
  `85:15:C4:4B:26:B9:5D:7D:99:02:1B:F2:A7:26:5A:57:D5:89:89:B7:0B:3F:DF:2B:E4:FD:3D:31:1C:F3:6E:CC`

This key has no secrecy value: the repository is public, so anyone can sign
an APK with it. It must never be treated as proof of origin.

The owner's real release keystore is separate, is never uploaded to GitHub,
and is used whenever `android/key.properties` is present. Only builds
without that configuration use this fixed test signature.

固定测试签名（仅测试用）：此 keystore 公开提交在仓库里，只为让每次
GitHub Actions 测试构建签名一致、可覆盖升级。它没有保密价值，任何人
都能用它签名，不能当作来源证明。正式版仍用维护者自有 keystore，
从未上传 GitHub；只有没有自有签名配置时才用这把测试签名。
