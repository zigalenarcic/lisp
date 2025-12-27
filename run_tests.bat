@echo off

setlocal EnableDelayedExpansion

for %%f in (test\test_*.lisp) do (
echo:
echo [1mTest %%f:[0m
echo [1m----------------------------------------------[0m
lisp %%f
if !ERRORLEVEL! NEQ 0 (
echo [1m----------------------------------------------[0m
echo [1mTest %%f [91mFAILED[0m[1m.[0m
goto ERROR
) ELSE (
echo [1m----------------------------------------------[0m
echo [1mTest %%f [92mOK[0m[1m.[0m
)
)

echo:
echo [1mAll tests [92mSUCCESSFUL[0m[1m.[0m
exit /b 0

:ERROR
echo:
rem echo [1mTest [91mFAILED[0m[1m.[0m
exit /b 1
