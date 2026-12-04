// =====================================================================
//  SEGREDOS DA MAQUETE (modelo)
//
//  1. Copie este arquivo e renomeie a cópia para:  segredos.h
//  2. Preencha os dados abaixo.
//  3. O segredos.h NUNCA vai para o GitHub (ele está no .gitignore).
// =====================================================================

#pragma once

// --- Rede Wi-Fi própria da maquete ---------------------------------
// É a rede recomendada nas oficinas: os celulares se conectam nela e o
// app encontra a maquete sempre no mesmo endereço, 192.168.4.1.
// O ModBus TCP não tem senha própria: quem protege a maquete é a senha
// desta rede (mínimo de 8 caracteres). Troque a senha padrão.
#define REDE_MAQUETE_NOME  "ESP32_Casa_Inteligente"
#define REDE_MAQUETE_SENHA "987654321"

// --- Página de controle local (plano B, pelo navegador) -------------
#define PAGINA_USUARIO     "admin"
#define PAGINA_SENHA       "1234"
