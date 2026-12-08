# Equalizer

Equalizador de sistema para macOS (14.2+): 10 bandas para **qualquer saída de áudio** — fones Bluetooth,
AirPods, alto-falantes do Mac, interfaces USB, monitores HDMI — sem instalar driver virtual.

- **Segue a saída do sistema** por padrão: troque de fone nos Ajustes ou na Central de Controle e o EQ vai junto.
  Também dá para fixar um aparelho específico no seletor do topo.
- 13 presets + presets próprios, curva interativa, 10 bandas (31 Hz – 16 kHz, ±12 dB), pré-amplificação,
  comparação A/B, proteção contra distorção e medidor de saída.
- **Mantém o volume durante chamadas** (anula o "ducking" que WhatsApp, FaceTime etc. aplicam aos outros apps).
- **Não usar o microfone do fone**: impede que o mic de um fone Bluetooth vire a entrada padrão — é ele que
  derruba o som para qualidade de telefone (perfil HFP, 16 kHz).
- Barra de menus com o essencial (liga/desliga, preset, graves/voz/agudos).
- **9 idiomas**: English, Português (Brasil), Español, Français, Deutsch, Italiano, 日本語, 한국어, 简体中文.
  Segue o idioma do macOS; dá para escolher outro em Ajustes (⌘,).

## Compilar e rodar

```sh
./build.sh              # gera build/Tono.app
./build.sh --install    # e copia para /Applications
open build/Tono.app
build/Tono.app/Contents/MacOS/Tono --selftest   # testes de DSP + pipeline real
```

Na primeira vez em que ligar, o macOS pede permissão de **Gravação de áudio do sistema**
(Ajustes › Privacidade e Segurança).

## Traduções

As chaves são o texto em inglês do código. A tabela fica em `scripts/translations.py`; rode
`python3 scripts/translations.py` para gerar `Resources/Localization/*.lproj`. Para um idioma novo:
coluna na tabela + código em `CFBundleLocalizations` (`Resources/Info.plist`) e em `SettingsView.languages`.

## Arte dos aparelhos

Fones de cabeça mostram uma ilustração própria (`Resources/Artwork/Headphones.png`, gerada por
`swift scripts/make-artwork.swift`); os demais aparelhos usam um SF Symbol conforme o tipo (AirPods,
alto-falante, monitor…). A regra fica em `DeviceArtwork` (`Sources/Equalizer/Views.swift`).
Nenhuma foto de fabricante vai para o repositório.

## Como funciona

```
apps ──► [Process Tap global, muted] ──► aggregate privado ──► IOProc: pré-amp → 10 biquads → soft clip ──► saída
```

O tap silencia o áudio original enquanto o EQ o lê e exclui o próprio app (sem realimentação). O aggregate usa
só o lado de saída do aparelho, então o EQ nunca abre o microfone de um fone Bluetooth.

### Anti-ducking em chamadas

O tap silenciado captura o áudio *antes* do ducking, mas o HAL abaixa a saída do próprio equalizador. Um
segundo tap, não silenciado, do próprio processo mede quanto sobrou; o motor aplica o ganho inverso (amostras
acima de 1,0 — o HAL trabalha em float e o ducking traz de volta ao nível original). A compensação só existe
enquanto `CallDetector` vê outro processo com captura **e** reprodução ativas (leitura a cada 50 ms) e cai a
zero no fim da chamada. Medido com chamada simulada (VoiceProcessingIO): sem compensação −33 dB; com −3 dB e
nenhum pico acima do nível normal ao encerrar.

## Migração da versão 1 ("QCY Equalizer")

Na primeira abertura, presets, curva e preferências do bundle antigo (`com.vdeserto.qcyequalizer`) são
importados. O aparelho fixo da v1 vira "seguir a saída do sistema".
