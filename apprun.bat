@echo off

cd /d "%~dp0"
call venv\Scripts\activate.bat || exit /b 1
echo Deploying App
python manage.py runserver

