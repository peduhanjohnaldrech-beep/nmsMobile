@echo off
echo Building Flutter release APK...
call flutter build apk --release
if %errorlevel% neq 0 (
    echo BUILD FAILED
    pause
    exit /b 1
)
echo.
echo Copying APK to web download folder...
copy /Y "build\app\outputs\flutter-apk\app-release.apk" "C:\xampp\htdocs\nms\public\nms.apk"
echo.
echo Done! APK is updated at nms\public\nms.apk
pause
