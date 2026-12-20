@echo off
title BangBang Engine
echo Iniciando a BangBang Engine no Projetor...
echo (O rastreador da camera XWF-1080P inicia e finaliza automaticamente junto com o jogo)
rem Projetor = "Tela 3" do Windows (indice 2 no Godot). Se a numeracao mudar, ajuste aqui.
set BANGBANG_SCREEN=3
godot --path "D:\projetos\Engine_BangBang\core_engine"
