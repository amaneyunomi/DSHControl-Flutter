@echo off
taskkill /f /im dsh_control_flutter.exe >nul 2>&1
timeout /t 2 /nobreak >nul
set SRC=\\tsclient\E\project\dsh-control-flutter\build\windows\x64\runner\Release
set LOG=\\tsclient\E\project\dsh-control-flutter\build\deploy_to_vm.log
echo === start > "%LOG%"
robocopy "%SRC%" "C:\dsh-test" /E /XF dsh-control.json /NFL /NDL /NJH /NJS /NP >> "%LOG%" 2>&1
echo ROBOCOPY_EXIT=%ERRORLEVEL% >> "%LOG%"
certutil -hashfile C:\dsh-test\data\app.so SHA256 >> "%LOG%" 2>&1
certutil -hashfile "%SRC%\data\app.so" SHA256 >> "%LOG%" 2>&1
start "" "C:\dsh-test\dsh_control_flutter.exe"
echo DONE >> "%LOG%"
