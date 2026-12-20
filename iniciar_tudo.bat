@echo off
title BangBang Engine - Sistema Completo
echo Iniciando a BangBang Engine (O rastreador de camera inicia e encerra automaticamente)...
rem Projetor = "Tela 3" do Windows (indice 2 no Godot). Se a numeracao mudar, ajuste aqui.
set BANGBANG_SCREEN=3
godot --path "D:\projetos\Engine_BangBang\core_engine"
