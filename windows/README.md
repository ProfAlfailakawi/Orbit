# Orbit for Windows

لوحة Orbit في تطبيق WinUI 3 أصلي مع WebView2 يعرض صفحات الخدمة والبيانات نفسها. يستوعب التطبيق تنقل Orbit المنشور للشريط الجانبي، ويستخدم ألوان النهار والليل من نظام التصميم. الودجات، الإشعارات، ActivityKit، Siri وApple Watch ما زالت تحتاج مقابلات Windows واختبارها قبل اعتبار التكافؤ مكتملاً.

## Build

Open windows/DesktopShell.csproj in Visual Studio with the Windows App SDK workload, or run on Windows:

    dotnet build windows/DesktopShell.csproj -c Release -p:Platform=x64 -p:AppxPackageSigningEnabled=false

The GitHub workflow creates an unsigned x64 MSIX artifact. The manifest still uses a placeholder publisher identity; replace it with the exact identity issued by Partner Center before store submission.

## Parity and release status

This first Windows shell is a native WinUI 3 package, not a PWA. It hosts the current service through WebView2. A successful CI package build proves compilation only; it does not prove feature parity or Windows runtime behavior.

Keep this pull request in draft until the Apple / Google / iPhone Duo capabilities are mapped to Windows, authentication, permissions, files, downloads, popups and deep links are exercised on Windows, and any native-only capabilities have a tested Windows equivalent or an explicit product decision. Do not submit to the Microsoft Store until the package identity and owner account are ready.
