#!/usr/bin/env python3
"""Gera Resources/Localization/<idioma>.lproj/{Localizable,InfoPlist}.strings.

A chave é o texto em inglês exatamente como está no código (inclusive o apóstrofo ’ e as reticências …).
Texto com interpolação vira %@ na chave. Para adicionar um idioma: inclua o código em LANGS, uma coluna em
cada entrada e o código em CFBundleLocalizations (Resources/Info.plist) e em SettingsView.languages.

Uso: python3 scripts/translations.py
"""
import os

LANGS = ["pt-BR", "es", "fr", "de", "it", "ja", "ko", "zh-Hans"]

# chave (en) → traduções na ordem de LANGS
T = {
    # aparelho / saída
    "Built-in": ["Integrado", "Integrado", "Intégré", "Integriert", "Integrato", "内蔵", "내장", "内建"],
    "Display": ["Monitor", "Pantalla", "Écran", "Display", "Monitor", "ディスプレイ", "디스플레이", "显示器"],
    "Audio output": ["Saída de áudio", "Salida de audio", "Sortie audio", "Audioausgang", "Uscita audio", "オーディオ出力", "오디오 출력", "音频输出"],
    "Equalizer": ["Equalizador", "Ecualizador", "Égaliseur", "Equalizer", "Equalizzatore", "イコライザ", "이퀄라이저", "均衡器"],
    "System Output (%@)": ["Saída do sistema (%@)", "Salida del sistema (%@)", "Sortie du système (%@)", "Systemausgabe (%@)", "Uscita di sistema (%@)", "システムの出力（%@）", "시스템 출력(%@)", "系统输出（%@）"],
    "System Output": ["Saída do sistema", "Salida del sistema", "Sortie du système", "Systemausgabe", "Uscita di sistema", "システムの出力", "시스템 출력", "系统输出"],
    "Choose Output": ["Escolher saída", "Elegir salida", "Choisir la sortie", "Ausgabe wählen", "Scegli uscita", "出力を選択", "출력 선택", "选择输出"],
    "Output device to equalize": ["Saída de áudio a equalizar", "Salida de audio que se ecualiza", "Sortie audio à égaliser", "Auszugleichendes Ausgabegerät", "Uscita audio da equalizzare", "イコライズする出力装置", "이퀄라이징할 출력 기기", "要均衡的输出设备"],
    "No output device": ["Nenhuma saída", "Sin salida", "Aucune sortie", "Kein Ausgabegerät", "Nessuna uscita", "出力装置なし", "출력 기기 없음", "无输出设备"],
    "Equalizer on": ["Equalizador ligado", "Ecualizador activado", "Égaliseur activé", "Equalizer an", "Equalizzatore attivo", "イコライザ オン", "이퀄라이저 켬", "均衡器已开启"],
    "Equalizer off": ["Equalizador desligado", "Ecualizador desactivado", "Égaliseur désactivé", "Equalizer aus", "Equalizzatore spento", "イコライザ オフ", "이퀄라이저 끔", "均衡器已关闭"],
    "Turn the equalizer on or off (⌘E)": ["Liga ou desliga o equalizador (⌘E)", "Activa o desactiva el ecualizador (⌘E)", "Active ou désactive l’égaliseur (⌘E)", "Equalizer ein- oder ausschalten (⌘E)", "Attiva o disattiva l’equalizzatore (⌘E)", "イコライザのオン/オフ（⌘E）", "이퀄라이저 켜기/끄기(⌘E)", "开启或关闭均衡器（⌘E）"],
    "Open Privacy Settings…": ["Abrir Privacidade…", "Abrir Privacidad…", "Ouvrir Confidentialité…", "Datenschutz öffnen …", "Apri Privacy…", "プライバシー設定を開く…", "개인정보 보호 설정 열기…", "打开隐私设置…"],
    "Try Again": ["Tentar de novo", "Reintentar", "Réessayer", "Erneut versuchen", "Riprova", "再試行", "다시 시도", "重试"],
    "Disconnected · turns on automatically when it reconnects": ["Desconectado · liga sozinho quando reconectar", "Desconectado · se activa solo al volver a conectarse", "Déconnecté · se réactive à la reconnexion", "Getrennt · schaltet sich beim Verbinden wieder ein", "Disconnesso · si riattiva alla riconnessione", "未接続・再接続時に自動でオン", "연결 끊김 · 다시 연결되면 자동으로 켜짐", "未连接 · 重新连接后自动开启"],
    "Disconnected": ["Desconectado", "Desconectado", "Déconnecté", "Getrennt", "Disconnesso", "未接続", "연결 끊김", "未连接"],
    "Connected via Bluetooth · %@ kHz": ["Conectado via Bluetooth · %@ kHz", "Conectado por Bluetooth · %@ kHz", "Connecté en Bluetooth · %@ kHz", "Über Bluetooth verbunden · %@ kHz", "Connesso via Bluetooth · %@ kHz", "Bluetooth 接続・%@ kHz", "Bluetooth로 연결됨 · %@kHz", "已通过蓝牙连接 · %@ kHz"],
    "Connected · %@ kHz": ["Conectado · %@ kHz", "Conectado · %@ kHz", "Connecté · %@ kHz", "Verbunden · %@ kHz", "Connesso · %@ kHz", "接続済み・%@ kHz", "연결됨 · %@kHz", "已连接 · %@ kHz"],
    "macOS hasn’t allowed system audio capture yet.": ["O macOS ainda não liberou a captura do áudio do sistema.", "macOS aún no ha permitido capturar el audio del sistema.", "macOS n’a pas encore autorisé la capture de l’audio système.", "macOS hat die Aufnahme des Systemaudios noch nicht erlaubt.", "macOS non ha ancora consentito l’acquisizione dell’audio di sistema.", "macOS でシステムオーディオの収録がまだ許可されていません。", "macOS에서 아직 시스템 오디오 캡처를 허용하지 않았습니다.", "macOS 尚未允许捕获系统音频。"],
    "Couldn’t turn on the equalizer.": ["Não foi possível ligar o equalizador.", "No se pudo activar el ecualizador.", "Impossible d’activer l’égaliseur.", "Der Equalizer konnte nicht eingeschaltet werden.", "Impossibile attivare l’equalizzatore.", "イコライザをオンにできませんでした。", "이퀄라이저를 켤 수 없습니다.", "无法开启均衡器。"],
    "An app selected the headset microphone in its own settings. Choose another microphone there.": ["Um app escolheu o microfone do fone nas próprias configurações. Troque por outro microfone nele.", "Una app eligió el micrófono de los auriculares en sus ajustes. Elige otro micrófono allí.", "Une app a choisi le micro du casque dans ses réglages. Choisissez un autre micro dans cette app.", "Eine App hat in ihren Einstellungen das Headset-Mikrofon gewählt. Wähle dort ein anderes Mikrofon.", "Un’app ha scelto il microfono delle cuffie nelle sue impostazioni. Scegli un altro microfono lì.", "アプリの設定でヘッドセットのマイクが選ばれています。そのアプリで別のマイクを選んでください。", "앱 설정에서 헤드셋 마이크가 선택되어 있습니다. 해당 앱에서 다른 마이크를 선택하세요.", "某个 App 在其设置中选择了耳机麦克风。请在该 App 中改用其他麦克风。"],
    "Headset microphone in use: Bluetooth lowers the sound quality until the call ends.": ["Microfone do fone em uso: o Bluetooth reduz a qualidade até a chamada acabar.", "Micrófono de los auriculares en uso: el Bluetooth reduce la calidad hasta que termine la llamada.", "Micro du casque utilisé : le Bluetooth réduit la qualité jusqu’à la fin de l’appel.", "Headset-Mikrofon aktiv: Bluetooth senkt die Klangqualität bis zum Ende des Anrufs.", "Microfono delle cuffie in uso: il Bluetooth riduce la qualità fino alla fine della chiamata.", "ヘッドセットのマイクを使用中：通話が終わるまで Bluetooth の音質が下がります。", "헤드셋 마이크 사용 중: 통화가 끝날 때까지 Bluetooth 음질이 낮아집니다.", "正在使用耳机麦克风：通话结束前蓝牙音质会降低。"],
    # presets
    "Presets": ["Presets", "Ajustes predefinidos", "Préréglages", "Voreinstellungen", "Preset", "プリセット", "프리셋", "预设"],
    "My Presets": ["Meus presets", "Mis ajustes", "Mes préréglages", "Meine Voreinstellungen", "I miei preset", "マイプリセット", "내 프리셋", "我的预设"],
    "Save Preset": ["Salvar preset", "Guardar ajuste", "Enregistrer le préréglage", "Voreinstellung sichern", "Salva preset", "プリセットを保存", "프리셋 저장", "存储预设"],
    "Name": ["Nome", "Nombre", "Nom", "Name", "Nome", "名前", "이름", "名称"],
    "Save": ["Salvar", "Guardar", "Enregistrer", "Sichern", "Salva", "保存", "저장", "存储"],
    "Cancel": ["Cancelar", "Cancelar", "Annuler", "Abbrechen", "Annulla", "キャンセル", "취소", "取消"],
    "Saves the current equalizer settings.": ["Guarda as configurações atuais do equalizador.", "Guarda la configuración actual del ecualizador.", "Enregistre les réglages actuels de l’égaliseur.", "Sichert die aktuellen Equalizer-Einstellungen.", "Salva le impostazioni attuali dell’equalizzatore.", "現在のイコライザ設定を保存します。", "현재 이퀄라이저 설정을 저장합니다.", "存储当前的均衡器设置。"],
    "Delete Preset": ["Apagar preset", "Eliminar ajuste", "Supprimer le préréglage", "Voreinstellung löschen", "Elimina preset", "プリセットを削除", "프리셋 삭제", "删除预设"],
    "Custom": ["Personalizado", "Personalizado", "Personnalisé", "Eigene", "Personalizzato", "カスタム", "사용자 설정", "自定义"],
    "On": ["Ligado", "Activado", "Activé", "Ein", "Attivo", "オン", "켬", "开"],
    "Disconnect": ["Desconectar", "Desconectar", "Déconnecter", "Trennen", "Disconnetti", "接続解除", "연결 해제", "断开连接"],
    "Connect %@": ["Conectar %@", "Conectar %@", "Connecter %@", "%@ verbinden", "Connetti %@", "%@ に接続", "%@ 연결", "连接 %@"],
    "Connecting…": ["Conectando…", "Conectando…", "Connexion…", "Verbinden …", "Connessione…", "接続中…", "연결 중…", "正在连接…"],
    "Couldn’t reach the headphones. Turn them on and try again.": ["Não foi possível falar com o fone. Ligue-o e tente de novo.", "No se pudo contactar con los auriculares. Enciéndelos e inténtalo de nuevo.", "Impossible de joindre le casque. Allumez-le et réessayez.", "Kopfhörer nicht erreichbar. Schalte sie ein und versuche es erneut.", "Impossibile raggiungere le cuffie. Accendile e riprova.", "ヘッドホンに接続できません。電源を入れてもう一度お試しください。", "헤드폰에 연결할 수 없습니다. 전원을 켜고 다시 시도하세요.", "无法连接耳机。请打开耳机后重试。"],
    "Preset": ["Preset", "Ajuste", "Préréglage", "Voreinstellung", "Preset", "プリセット", "프리셋", "预设"],
    "preset.flat": ["Original", "Original", "Original", "Original", "Originale", "オリジナル", "원음", "原声"],
    "preset.bassBoost": ["Mais graves", "Más graves", "Basses renforcées", "Mehr Bass", "Più bassi", "低音ブースト", "저음 강화", "低音增强"],
    "preset.bassMax": ["Graves intensos", "Graves intensos", "Basses intenses", "Bass maximal", "Bassi intensi", "重低音", "강한 저음", "强劲低音"],
    "preset.trebleBoost": ["Mais brilho", "Más agudos", "Aigus renforcés", "Mehr Höhen", "Più alti", "高音ブースト", "고음 강화", "高音增强"],
    "preset.loudness": ["Volume baixo", "Volumen bajo", "Faible volume", "Leise hören", "Volume basso", "小音量", "작은 볼륨", "小音量"],
    "preset.vocal": ["Voz clara", "Voz clara", "Voix claire", "Klare Stimmen", "Voce chiara", "ボーカル", "보컬", "人声"],
    "preset.podcast": ["Podcast e vídeos", "Pódcast y vídeos", "Podcasts et vidéos", "Podcasts & Videos", "Podcast e video", "ポッドキャスト・動画", "팟캐스트 및 동영상", "播客和视频"],
    "preset.rock": ["Rock", "Rock", "Rock", "Rock", "Rock", "ロック", "록", "摇滚"],
    "preset.pop": ["Pop", "Pop", "Pop", "Pop", "Pop", "ポップ", "팝", "流行"],
    "preset.electronic": ["Eletrônica", "Electrónica", "Électronique", "Elektronisch", "Elettronica", "エレクトロニック", "일렉트로닉", "电子"],
    "preset.hipHop": ["Hip-Hop", "Hip-hop", "Hip-hop", "Hip-Hop", "Hip-hop", "ヒップホップ", "힙합", "嘻哈"],
    "preset.jazz": ["Jazz", "Jazz", "Jazz", "Jazz", "Jazz", "ジャズ", "재즈", "爵士"],
    "preset.classical": ["Clássica", "Clásica", "Classique", "Klassik", "Classica", "クラシック", "클래식", "古典"],
    # editor
    "Compare Without EQ": ["Comparar sem EQ", "Comparar sin EQ", "Comparer sans EQ", "Ohne EQ vergleichen", "Confronta senza EQ", "EQ なしと比較", "EQ 없이 비교", "与无均衡对比"],
    "Hear the original sound without turning the equalizer off (⌘B)": ["Ouve o som original sem desligar o equalizador (⌘B)", "Escucha el sonido original sin desactivar el ecualizador (⌘B)", "Écoutez le son d’origine sans désactiver l’égaliseur (⌘B)", "Originalklang hören, ohne den Equalizer auszuschalten (⌘B)", "Ascolta il suono originale senza spegnere l’equalizzatore (⌘B)", "イコライザをオフにせずに元の音を聴く（⌘B）", "이퀄라이저를 끄지 않고 원음 듣기(⌘B)", "无需关闭均衡器即可试听原声（⌘B）"],
    "Reset": ["Redefinir", "Restablecer", "Réinitialiser", "Zurücksetzen", "Ripristina", "リセット", "재설정", "复位"],
    "Back to the original sound": ["Volta ao som original", "Vuelve al sonido original", "Revenir au son d’origine", "Zurück zum Originalklang", "Torna al suono originale", "元の音に戻す", "원음으로 되돌리기", "恢复原声"],
    "Prevent Distortion": ["Evitar distorção", "Evitar distorsión", "Éviter la distorsion", "Verzerrung vermeiden", "Evita distorsione", "歪みを防止", "왜곡 방지", "防止失真"],
    "Lowers the digital volume by the curve’s largest boost": ["Reduz o volume digital pelo maior reforço da curva", "Baja el volumen digital según el mayor refuerzo de la curva", "Réduit le volume numérique du plus fort renforcement de la courbe", "Senkt die digitale Lautstärke um die stärkste Anhebung der Kurve", "Riduce il volume digitale del maggiore aumento della curva", "カーブの最大ブースト分だけデジタル音量を下げます", "곡선의 최대 증폭만큼 디지털 볼륨을 낮춥니다", "按曲线的最大增益降低数字音量"],
    "Output Gain": ["Ganho de saída", "Ganancia de salida", "Gain de sortie", "Ausgangspegel", "Guadagno in uscita", "出力ゲイン", "출력 게인", "输出增益"],
    "Raises or lowers the volume before the equalizer. Double-click to return to 0 dB.": ["Aumenta ou reduz o volume antes do equalizador. Duplo clique volta a 0 dB.", "Sube o baja el volumen antes del ecualizador. Doble clic para volver a 0 dB.", "Augmente ou réduit le volume avant l’égaliseur. Double-cliquez pour revenir à 0 dB.", "Erhöht oder senkt die Lautstärke vor dem Equalizer. Doppelklick setzt auf 0 dB zurück.", "Alza o abbassa il volume prima dell’equalizzatore. Doppio clic per tornare a 0 dB.", "イコライザの前で音量を上げ下げします。ダブルクリックで 0 dB に戻ります。", "이퀄라이저 앞단에서 볼륨을 높이거나 낮춥니다. 더블 클릭하면 0 dB로 돌아갑니다.", "在均衡器之前提高或降低音量。双击恢复为 0 dB。"],
    "Final volume sent to the headphones: preamp %@ dB, minus %@ dB from Prevent Distortion.": ["Volume final enviado ao fone: pré-amplificação %@ dB, menos %@ dB de Evitar distorção.", "Volumen final enviado a los auriculares: preamplificador %@ dB, menos %@ dB de Evitar distorsión.", "Volume final envoyé au casque : préampli %@ dB, moins %@ dB d’Éviter la distorsion.", "Endlautstärke an den Kopfhörer: Vorverstärkung %@ dB, minus %@ dB durch Verzerrung vermeiden.", "Volume finale inviato alle cuffie: preamplificazione %@ dB, meno %@ dB di Evita distorsione.", "ヘッドホンへの最終音量：プリアンプ %@ dB、歪み防止で %@ dB 減。", "헤드폰으로 가는 최종 볼륨: 프리앰프 %@ dB, 왜곡 방지로 %@ dB 감소.", "发送到耳机的最终音量：前置放大 %@ dB，防止失真减去 %@ dB。"],
    "Preamp": ["Pré-amplificação", "Preamplificador", "Préampli", "Vorverstärkung", "Preamplificazione", "プリアンプ", "프리앰프", "前置放大"],
    "%@ kilohertz": ["%@ quilohertz", "%@ kilohercios", "%@ kilohertz", "%@ Kilohertz", "%@ kilohertz", "%@キロヘルツ", "%@킬로헤르츠", "%@千赫"],
    "%@ hertz": ["%@ hertz", "%@ hercios", "%@ hertz", "%@ Hertz", "%@ hertz", "%@ヘルツ", "%@헤르츠", "%@赫兹"],
    "%@ decibels": ["%@ decibéis", "%@ decibelios", "%@ décibels", "%@ Dezibel", "%@ decibel", "%@デシベル", "%@데시벨", "%@分贝"],
    "Drag a point to adjust · ↑/↓ for fine steps · double-click resets": ["Arraste um ponto para ajustar · ↑/↓ para ajuste fino · duplo clique zera", "Arrastra un punto para ajustar · ↑/↓ para ajuste fino · doble clic restablece", "Faites glisser un point pour régler · ↑/↓ pour affiner · double-clic pour réinitialiser", "Punkt ziehen zum Anpassen · ↑/↓ für feine Schritte · Doppelklick setzt zurück", "Trascina un punto per regolare · ↑/↓ per la regolazione fine · doppio clic per azzerare", "点をドラッグして調整・↑/↓ で微調整・ダブルクリックでリセット", "점을 드래그하여 조절 · ↑/↓로 미세 조정 · 이중 클릭하면 재설정", "拖移点进行调节 · ↑/↓ 微调 · 连按两下复位"],
    "Equalizer response curve": ["Curva de resposta do equalizador", "Curva de respuesta del ecualizador", "Courbe de réponse de l’égaliseur", "Frequenzgang des Equalizers", "Curva di risposta dell’equalizzatore", "イコライザの周波数特性", "이퀄라이저 응답 곡선", "均衡器响应曲线"],
    "Off": ["Desligado", "Desactivado", "Désactivé", "Aus", "Spento", "オフ", "끔", "关闭"],
    "Bypassed · comparing": ["Sem EQ · comparando", "Sin EQ · comparando", "Sans EQ · comparaison", "Ohne EQ · Vergleich", "Senza EQ · confronto", "EQ なし・比較中", "EQ 없음 · 비교 중", "无均衡 · 对比中"],
    "Equalizing": ["Equalizando", "Ecualizando", "Égalisation", "Aktiv", "Equalizzazione attiva", "イコライズ中", "이퀄라이징 중", "均衡中"],
    "Bass": ["Graves", "Graves", "Basses", "Bass", "Bassi", "低音", "저음", "低音"],
    "Voice": ["Voz", "Voz", "Voix", "Stimme", "Voce", "ボーカル", "보컬", "人声"],
    "Treble": ["Brilho", "Agudos", "Aigus", "Höhen", "Alti", "高音", "고음", "高音"],
    # chamadas / microfone
    "Keep volume during calls": ["Manter o volume durante chamadas", "Mantener el volumen durante llamadas", "Garder le volume pendant les appels", "Lautstärke bei Anrufen beibehalten", "Mantieni il volume durante le chiamate", "通話中も音量を維持", "통화 중 볼륨 유지", "通话时保持音量"],
    "Don’t use the headset microphone": ["Não usar o microfone do fone", "No usar el micrófono de los auriculares", "Ne pas utiliser le micro du casque", "Headset-Mikrofon nicht verwenden", "Non usare il microfono delle cuffie", "ヘッドセットのマイクを使わない", "헤드셋 마이크 사용 안 함", "不使用耳机麦克风"],
    "Sound": ["Som", "Sonido", "Son", "Klang", "Suono", "サウンド", "사운드", "声音"],
    "Calls": ["Chamadas", "Llamadas", "Appels", "Anrufe", "Chiamate", "通話", "통화", "通话"],
    "General": ["Geral", "General", "Général", "Allgemein", "Generali", "一般", "일반", "通用"],
    "Calling apps won’t lower other audio.": ["Apps de chamada não abaixam o som dos outros apps.", "Las apps de llamadas no bajarán el resto del audio.", "Les apps d’appel ne baisseront plus les autres sons.", "Anruf-Apps machen andere Audioquellen nicht leiser.", "Le app di chiamata non abbasseranno l’altro audio.", "通話アプリがほかのオーディオの音量を下げなくなります。", "통화 앱이 다른 오디오 소리를 줄이지 않습니다.", "通话 App 不会降低其他音频的音量。"],
    "Keeps Bluetooth headphones in high quality by using another microphone for calls.": ["Mantém fones Bluetooth em alta qualidade usando outro microfone nas chamadas.", "Mantiene los auriculares Bluetooth en alta calidad usando otro micrófono en las llamadas.", "Garde les écouteurs Bluetooth en haute qualité en utilisant un autre micro pour les appels.", "Hält Bluetooth-Kopfhörer in hoher Qualität, indem Anrufe ein anderes Mikrofon nutzen.", "Mantiene le cuffie Bluetooth in alta qualità usando un altro microfono per le chiamate.", "通話に別のマイクを使い、Bluetooth ヘッドフォンを高音質のまま保ちます。", "통화에 다른 마이크를 사용하여 Bluetooth 헤드폰을 고음질로 유지합니다.", "通话时改用其他麦克风，让蓝牙耳机保持高音质。"],
    "Connect another microphone to use this option.": ["Conecte outro microfone para usar esta opção.", "Conecta otro micrófono para usar esta opción.", "Connectez un autre micro pour utiliser cette option.", "Schließe ein anderes Mikrofon an, um diese Option zu nutzen.", "Collega un altro microfono per usare questa opzione.", "このオプションを使うには別のマイクを接続してください。", "이 옵션을 사용하려면 다른 마이크를 연결하세요.", "连接其他麦克风以使用此选项。"],
    "Microphone for calls": ["Microfone das chamadas", "Micrófono para llamadas", "Micro pour les appels", "Mikrofon für Anrufe", "Microfono per le chiamate", "通話用マイク", "통화용 마이크", "通话麦克风"],
    "Automatic": ["Automático", "Automático", "Automatique", "Automatisch", "Automatico", "自動", "자동", "自动"],
    "Call detected · volume preserved": ["Chamada detectada · volume preservado", "Llamada detectada · volumen mantenido", "Appel détecté · volume préservé", "Anruf erkannt · Lautstärke beibehalten", "Chiamata rilevata · volume mantenuto", "通話を検出・音量を維持中", "통화 감지됨 · 볼륨 유지 중", "检测到通话 · 已保持音量"],
    # ajustes / barra de menus
    "Language": ["Idioma", "Idioma", "Langue", "Sprache", "Lingua", "言語", "언어", "语言"],
    "System Default": ["Padrão do sistema", "Predeterminado del sistema", "Langue du système", "Systemstandard", "Predefinita di sistema", "システムのデフォルト", "시스템 기본값", "系统默认"],
    "Restart Tono to apply the new language.": ["Reabra o Tono para aplicar o novo idioma.", "Reinicia Tono para aplicar el nuevo idioma.", "Relancez Tono pour appliquer la nouvelle langue.", "Starte Tono neu, um die Sprache zu übernehmen.", "Riavvia Tono per applicare la nuova lingua.", "新しい言語を適用するにはTono を再起動してください。", "새 언어를 적용하려면 Tono를 다시 시작하세요.", "重新启动Tono 以应用新语言。"],
    "Restart Now": ["Reabrir agora", "Reiniciar ahora", "Relancer", "Jetzt neu starten", "Riavvia ora", "今すぐ再起動", "지금 다시 시작", "立即重新启动"],
    "Open Tono…": ["Abrir Tono…", "Abrir Tono…", "Ouvrir Tono…", "Tono öffnen …", "Apri Tono…", "Tono を開く…", "Tono 열기…", "打开 Tono…"],
    "Settings…": ["Ajustes…", "Ajustes…", "Réglages…", "Einstellungen …", "Impostazioni…", "設定…", "설정…", "设置…"],
    "Quit": ["Sair", "Salir", "Quitter", "Beenden", "Esci", "終了", "종료", "退出"],
    # erros
    "The output device isn’t available. Connect it and try again.": ["A saída de áudio não está disponível. Conecte o aparelho e tente de novo.", "La salida de audio no está disponible. Conéctala y vuelve a intentarlo.", "La sortie audio n’est pas disponible. Connectez-la et réessayez.", "Das Ausgabegerät ist nicht verfügbar. Verbinde es und versuche es erneut.", "L’uscita audio non è disponibile. Collegala e riprova.", "出力装置を利用できません。接続してから再試行してください。", "출력 기기를 사용할 수 없습니다. 연결한 후 다시 시도하세요.", "输出设备不可用。请连接后重试。"],
    "The output device disconnected. The equalizer turns back on when it reconnects.": ["A saída de áudio desconectou. O equalizador volta sozinho quando ela reconectar.", "La salida de audio se desconectó. El ecualizador se reactivará cuando vuelva a conectarse.", "La sortie audio s’est déconnectée. L’égaliseur se réactivera à la reconnexion.", "Das Ausgabegerät wurde getrennt. Der Equalizer schaltet sich beim Verbinden wieder ein.", "L’uscita audio si è disconnessa. L’equalizzatore si riattiverà alla riconnessione.", "出力装置の接続が切れました。再接続するとイコライザが自動でオンになります。", "출력 기기의 연결이 끊겼습니다. 다시 연결되면 이퀄라이저가 켜집니다.", "输出设备已断开。重新连接后均衡器会自动开启。"],
    "Couldn’t create the audio callback": ["Não foi possível criar o callback de áudio", "No se pudo crear el callback de audio", "Impossible de créer le rappel audio", "Audio-Callback konnte nicht erstellt werden", "Impossibile creare il callback audio", "オーディオコールバックを作成できませんでした", "오디오 콜백을 만들 수 없습니다", "无法创建音频回调"],
    "Couldn’t start audio": ["Não foi possível iniciar o áudio", "No se pudo iniciar el audio", "Impossible de démarrer l’audio", "Audio konnte nicht gestartet werden", "Impossibile avviare l’audio", "オーディオを開始できませんでした", "오디오를 시작할 수 없습니다", "无法启动音频"],
    "Couldn’t create the process tap": ["Não foi possível criar o process tap", "No se pudo crear el process tap", "Impossible de créer le process tap", "Process Tap konnte nicht erstellt werden", "Impossibile creare il process tap", "プロセスタップを作成できませんでした", "프로세스 탭을 만들 수 없습니다", "无法创建进程音频捕获"],
    "Couldn’t create the aggregate device": ["Não foi possível criar o dispositivo agregado", "No se pudo crear el dispositivo agregado", "Impossible de créer le périphérique agrégé", "Kombiniertes Gerät konnte nicht erstellt werden", "Impossibile creare il dispositivo aggregato", "機器セットを作成できませんでした", "통합 기기를 만들 수 없습니다", "无法创建聚集设备"],
}

INFO = {  # InfoPlist.strings
    "CFBundleDisplayName": ["Tono", "Tono", "Tono", "Tono", "Tono", "Tono", "Tono", "Tono"],
    "NSBluetoothAlwaysUsageDescription": [
        "O Tono usa o Bluetooth para conectar e desconectar seus fones.",
        "Tono usa Bluetooth para conectar y desconectar tus auriculares.",
        "Tono utilise le Bluetooth pour connecter et déconnecter votre casque.",
        "Tono verwendet Bluetooth, um deine Kopfhörer zu verbinden und zu trennen.",
        "Tono usa il Bluetooth per connettere e disconnettere le cuffie.",
        "Tono は、ヘッドホンの接続と切断に Bluetooth を使用します。",
        "Tono는 헤드폰을 연결하고 연결 해제하는 데 Bluetooth를 사용합니다.",
        "Tono 使用蓝牙来连接和断开耳机。",
    ],
    "NSAudioCaptureUsageDescription": [
        "O Tono captura o áudio do sistema para equalizá-lo antes de enviá-lo à sua saída de áudio.",
        "Tono captura el audio del sistema para ecualizarlo antes de enviarlo a tu salida de audio.",
        "Tono capte l’audio du système pour l’égaliser avant de l’envoyer à votre sortie audio.",
        "Tono nimmt das Systemaudio auf, um es vor der Ausgabe auf deinem Audiogerät zu entzerren.",
        "Tono acquisisce l’audio di sistema per equalizzarlo prima di inviarlo alla tua uscita audio.",
        "Tono は、出力装置に送る前にシステムオーディオをイコライズするために収録します。",
        "Tono는 출력 기기로 보내기 전에 시스템 오디오를 이퀄라이징하기 위해 캡처합니다.",
        "Tono 会捕获系统音频，在发送到输出设备之前进行均衡处理。",
    ],
}


def esc(s: str) -> str:
    return s.replace("\\", "\\\\").replace('"', '\\"')


def write(path: str, pairs):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        for k, v in pairs:
            f.write(f'"{esc(k)}" = "{esc(v)}";\n')


root = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "Resources", "Localization")
for table in (T, INFO):
    for k, vs in table.items():
        assert len(vs) == len(LANGS), f"{k}: {len(vs)} traduções, esperado {len(LANGS)}"

# inglês: só os textos que não são o próprio texto da chave (presets e Info.plist)
write(os.path.join(root, "en.lproj", "Localizable.strings"),
      [(k, k) for k in T if not k.startswith("preset.")] +
      [("preset.flat", "Original"), ("preset.bassBoost", "Bass Boost"), ("preset.bassMax", "Deep Bass"),
       ("preset.trebleBoost", "Treble Boost"), ("preset.loudness", "Low Volume"), ("preset.vocal", "Vocal"),
       ("preset.podcast", "Podcasts & Videos"), ("preset.rock", "Rock"), ("preset.pop", "Pop"),
       ("preset.electronic", "Electronic"), ("preset.hipHop", "Hip-Hop"), ("preset.jazz", "Jazz"),
       ("preset.classical", "Classical")])
write(os.path.join(root, "en.lproj", "InfoPlist.strings"),
      [("CFBundleDisplayName", "Tono"),
       ("NSBluetoothAlwaysUsageDescription", "Tono uses Bluetooth to connect and disconnect your headphones."),
       ("NSAudioCaptureUsageDescription", "Tono captures system audio to apply equalization before sending it to your output device.")])
for i, lang in enumerate(LANGS):
    write(os.path.join(root, f"{lang}.lproj", "Localizable.strings"), [(k, v[i]) for k, v in T.items()])
    write(os.path.join(root, f"{lang}.lproj", "InfoPlist.strings"), [(k, v[i]) for k, v in INFO.items()])
print(f"{len(T)} textos × {len(LANGS) + 1} idiomas → {os.path.normpath(root)}")
