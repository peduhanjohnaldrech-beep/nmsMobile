# NMS Mobile — Nutrition Monitoring System (Android)

Flutter Android companion app for the NMS web system.

Full documentation (web + mobile combined): [`../nms/README.md`](../nms/README.md)

- **API:** https://kabnms.duckdns.org/api
- **Mobile repo:** https://github.com/peduhanjohnaldrech-beep/nmsMobile
- **Web repo:** https://github.com/peduhanjohnaldrech-beep/nms

## Build

```bash
# Release APK
flutter build apk --release --target-platform android-arm64
# Output: build\app\outputs\flutter-apk\app-release.apk

# Debug APK
flutter build apk --debug --target-platform android-arm64
```
