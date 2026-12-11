@echo off
rem PDF 를 이 파일 위로 끌어다 놓으면 같은 폴더에 .mxl(MusicXML) 이 만들어집니다.
chcp 65001 >nul
set PYTHONUTF8=1
if "%~1"=="" (
  echo 사용법: PDF 파일^(또는 폴더^)을 이 .bat 파일 위로 끌어다 놓으세요.
  echo         또는: pdf2musicxml.bat 악보.pdf [-o 결과폴더]
  pause
  exit /b 1
)
python "%~dp0pdf2musicxml.py" %*
echo.
pause
