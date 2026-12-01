@echo off
chcp 65001 >nul
cd /d "%~dp0"

echo ============================================
echo  ScanMaster - 推送代码到 GitHub 触发 IPA 构建
echo ============================================
echo.

set /p REPO_URL="请输入你的 GitHub 仓库地址（例如 https://github.com/你的用户名/scanmaster.git）："

if "%REPO_URL%"=="" (
    echo 错误：仓库地址不能为空。
    pause
    exit /b 1
)

echo.
echo [1/3] 设置远程仓库...
git remote remove origin 2>nul
git remote add origin "%REPO_URL%"

echo [2/3] 推送代码（首次可能需要登录 GitHub）...
git branch -M main
git push -u origin main

if errorlevel 1 (
    echo.
    echo 推送失败。常见原因：
    echo   - 仓库地址写错
    echo   - GitHub 登录失败（需要安装 Git 并配置凭据）
    echo 请检查后重新运行本脚本。
    pause
    exit /b 1
)

echo.
echo [3/3] 推送成功！GitHub Actions 已自动开始构建 IPA。
echo.
echo 下一步（在浏览器中操作）：
echo   1. 打开你的 GitHub 仓库页面
echo   2. 点顶部 "Actions" 标签
echo   3. 左侧选 "Build ScanMaster IPA"
echo   4. 等 5-10 分钟构建完成
echo   5. 在页面底部 Artifacts 区下载 ScanMaster-adhoc-ipa
echo   6. 解压得到 ScanMaster.ipa
echo.
pause
