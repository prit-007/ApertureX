import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Centralized internationalized strings and localization delegate for ApertureX (#10).
class AppStrings {
  const AppStrings(this.locale);

  final Locale locale;

  static const List<Locale> supportedLocales = [
    Locale('en'),
    Locale('es'),
    Locale('de'),
    Locale('fr'),
    Locale('ja'),
    Locale('zh'),
  ];

  static AppStrings of(BuildContext context) {
    return Localizations.of<AppStrings>(context, AppStrings) ??
        const AppStrings(Locale('en'));
  }

  String _t(Map<String, String> translations, String enDefault) {
    return translations[locale.languageCode] ?? enDefault;
  }

  String _fmt(
    Map<String, String> translations,
    String enDefault,
    List<Object?> args,
  ) {
    var out = translations[locale.languageCode] ?? enDefault;
    for (var i = 0; i < args.length; i++) {
      out = out.replaceAll('{$i}', '${args[i]}');
    }
    return out;
  }

  // --- General Navigation & Headers ---
  String get appName => 'ApertureX';
  String get gallery => _t({
        'es': 'Galería',
        'de': 'Galerie',
        'fr': 'Galerie',
        'ja': 'ギャラリー',
        'zh': '图库',
      }, 'Gallery');

  String get editor => _t({
        'es': 'Editor',
        'de': 'Editor',
        'fr': 'Éditeur',
        'ja': 'エディター',
        'zh': '编辑器',
      }, 'Editor');

  String get settings => _t({
        'es': 'Ajustes',
        'de': 'Einstellungen',
        'fr': 'Paramètres',
        'ja': '設定',
        'zh': '设置',
      }, 'Settings');

  String get settingsHub => _t({
        'es': 'Panel de Ajustes',
        'de': 'Einstellungs-Hub',
        'fr': 'Centre de Paramètres',
        'ja': '設定ハブ',
        'zh': '设置中心',
      }, 'Settings Hub');

  String get workspaceAndShell => _t({
        'es': 'Espacio de trabajo y estructura',
        'de': 'Arbeitsbereich & Shell',
        'fr': 'Espace de travail et interface',
        'ja': 'ワークスペースとシェル',
        'zh': '工作区与界面',
      }, 'Workspace & Shell');

  String get workspaceAndShellDesc => _t({
        'es': 'Estructuras duales (Lightroom / Snapseed), tema, interfaz translúcida',
        'de': 'Duale Shells (Lightroom / Snapseed), Theme, Glasmorphismus',
        'fr': 'Double interface (Lightroom / Snapseed), thème, interface translucide',
        'ja': 'デュアルシェル（Lightroom / Snapseed）、テーマ、透過UI',
        'zh': '双重界面（Lightroom / Snapseed）、主题、拟玻质感UI',
      }, 'Dual shells (Lightroom / Snapseed), theme, glassmorphic UI');

  String get stylusAndInput => _t({
        'es': 'Lápiz y entrada táctil',
        'de': 'Stylus & Eingabe',
        'fr': 'Stylet et saisie',
        'ja': 'スタイラスと入力',
        'zh': '手写笔与输入',
      }, 'Stylus & Input');

  String get stylusAndInputDesc => _t({
        'es': 'Rechazo de palma, sensibilidad a la presión, borrador invertido',
        'de': 'Handflächenerkennung, Druckempfindlichkeit, Stiftradiermodus',
        'fr': 'Rejet de la paume, sensibilité à la pression, gomme inversée',
        'ja': 'パームリジェクション、筆圧感知、反転消しゴム',
        'zh': '防手掌误触、压感灵敏度、笔尾橡皮擦',
      }, 'Palm rejection, pressure sensitivity, inverted stylus eraser');

  String get exportDefaults => _t({
        'es': 'Predeterminados de exportación',
        'de': 'Export-Standardwerte',
        'fr': 'Valeurs d\'exportation par défaut',
        'ja': '書き出しのデフォルト',
        'zh': '默认导出设置',
      }, 'Export Defaults');

  String get exportDefaultsDesc => _t({
        'es': 'Calidad JPEG, dimensiones máximas, firma C2PA fuera de línea',
        'de': 'Standard-JPEG-Qualität, maximale Abmessungen, C2PA-Offline-Signatur',
        'fr': 'Qualité JPEG par défaut, dimensions maximales, signature C2PA hors ligne',
        'ja': '標準JPEG品質、最大解像度、C2PAオフライン署名',
        'zh': '默认JPEG画质、最大尺寸、C2PA离线签名',
      }, 'Default JPEG quality, max dimensions, C2PA offline signing');

  String get privacyAndLocalAi => _t({
        'es': 'Privacidad e IA local',
        'de': 'Datenschutz & Lokale KI',
        'fr': 'Confidentialité et IA locale',
        'ja': 'プライバシーとローカルAI',
        'zh': '隐私与本地AI',
      }, 'Privacy & Local AI');

  String get privacyAndLocalAiDesc => _t({
        'es': 'Inferencia neuronal en el dispositivo, descarga de modelos, cero telemetría',
        'de': 'On-Device neuronale Inferenz, Modell-Downloads, null Telemetrie',
        'fr': 'Inférence neuronale sur l\'appareil, téléchargement de modèles, zéro télémétrie',
        'ja': 'デバイス内ニューラル推論、モデルダウンロード、テレメトリゼロ',
        'zh': '设备端神经网络推理、模型下载、零遥测',
      }, 'On-device neural inference consent, model downloads, zero telemetry');

  String get aboutApertureX => _t({
        'es': 'Acerca de ApertureX',
        'de': 'Über ApertureX',
        'fr': 'À propos d\'ApertureX',
        'ja': 'ApertureX について',
        'zh': '关于 ApertureX',
      }, 'About ApertureX');

  String get aboutApertureXDesc => _t({
        'es': 'Versión, desarrolladores, licencias de código abierto, garantía en dispositivo',
        'de': 'App-Version, Entwickler, Open-Source-Lizenzen, On-Device-Garantie',
        'fr': 'Version de l\'application, développeurs, licences libres, garantie sur l\'appareil',
        'ja': 'アプリバージョン、開発者、オープンソースライセンス、デバイス内保証',
        'zh': '应用版本、开发者、开源许可证、设备端保证',
      }, 'App version, developers, open-source licenses, on-device guarantee');

  // --- Workspace & Shell Sheet Strings ---
  String get editorShellLayout => _t({
        'es': 'Estructura del editor',
        'de': 'Editor-Shell-Layout',
        'fr': 'Disposition de l\'éditeur',
        'ja': 'エディターシェル配置',
        'zh': '编辑器界面布局',
      }, 'Editor Shell Layout');

  String get panelsLightroom => _t({
        'es': 'Paneles (Lightroom)',
        'de': 'Panels (Lightroom)',
        'fr': 'Panneaux (Lightroom)',
        'ja': 'パネル（Lightroom）',
        'zh': '面板（Lightroom）',
      }, 'Panels (Lightroom)');

  String get gesturesSnapseed => _t({
        'es': 'Gestos (Snapseed)',
        'de': 'Gesten (Snapseed)',
        'fr': 'Gestes (Snapseed)',
        'ja': 'ジェスチャー（Snapseed）',
        'zh': '手势（Snapseed）',
      }, 'Gestures (Snapseed)');

  String get themeMode => _t({
        'es': 'Modo de tema',
        'de': 'Theme-Modus',
        'fr': 'Mode de thème',
        'ja': 'テーマモード',
        'zh': '主题模式',
      }, 'Theme Mode');

  String get systemTheme => _t({
        'es': 'Sistema',
        'de': 'System',
        'fr': 'Système',
        'ja': 'システム',
        'zh': '跟随系统',
      }, 'System');

  String get lightTheme => _t({
        'es': 'Claro',
        'de': 'Hell',
        'fr': 'Clair',
        'ja': 'ライト',
        'zh': '浅色',
      }, 'Light');

  String get darkTheme => _t({
        'es': 'Oscuro',
        'de': 'Dunkel',
        'fr': 'Sombre',
        'ja': 'ダーク',
        'zh': '深色',
      }, 'Dark');

  String get glassmorphicUi => _t({
        'es': 'Interfaz translúcida',
        'de': 'Glasmorphismus-UI',
        'fr': 'Interface translucide',
        'ja': 'グラスモフィズムUI',
        'zh': '拟玻质感UI',
      }, 'Glassmorphic UI');

  String get glassmorphicUiDesc => _t({
        'es': 'Paneles y HUD de cristal esmerilado translúcido para ver la foto detrás',
        'de': 'Durchscheinende Milchglas-Panels und HUD, damit das Foto sichtbar bleibt',
        'fr': 'Panneaux et affichage translucides en verre dépoli pour voir la photo',
        'ja': '写真が見通せる半透明すりガラス調パネルとHUD',
        'zh': '半透明磨砂玻璃面板与HUD，使照片在控件下方隐现',
      }, 'Translucent frosted-glass panels and HUD so photo stays visible');

  // --- Stylus & Input Sheet Strings ---
  String get palmRejection => _t({
        'es': 'Rechazo de palma',
        'de': 'Handflächenerkennung',
        'fr': 'Rejet de la paume',
        'ja': 'パームリジェクション',
        'zh': '防手掌误触',
      }, 'Palm Rejection');

  String get palmRejectionDesc => _t({
        'es': 'Rechaza toques táctiles mientras se utiliza el lápiz activo',
        'de': 'Touch-Eingaben ignorieren, wenn ein aktiver Stift verwendet wird',
        'fr': 'Rejette les événements tactiles lors de l\'utilisation d\'un stylet actif',
        'ja': 'アクティブペン使用中のタッチ入力を無視',
        'zh': '使用主动式电磁笔时忽略手掌触摸输入',
      }, 'Reject touch pointer events when using active pen');

  String get pressureSensitivity => _t({
        'es': 'Sensibilidad a la presión',
        'de': 'Druckempfindlichkeit',
        'fr': 'Sensibilité à la pression',
        'ja': '筆圧感知',
        'zh': '压感灵敏度',
      }, 'Pressure Sensitivity');

  String get pressureSensitivityDesc => _t({
        'es': 'Varía el flujo del pincel con la presión dinámica del lápiz (event.pressure)',
        'de': 'Pinselstärke dynamisch mit Stiftdruck variieren (event.pressure)',
        'fr': 'Varie le flux du pinceau avec la pression dynamique du stylet (event.pressure)',
        'ja': 'ペンの筆圧に応じてブラシ流量を動的に変化（event.pressure）',
        'zh': '根据笔尖下压实时改变画笔流量与不透明度（event.pressure）',
      }, 'Vary brush flow with dynamic pen pressure (event.pressure)');

  String get invertedStylusSupport => _t({
        'es': 'Compatibilidad con lápiz invertido',
        'de': 'Stiftradiermodus-Unterstützung',
        'fr': 'Prise en charge du stylet inversé',
        'ja': '反転スタイラス対応',
        'zh': '支持笔尾橡皮擦',
      }, 'Inverted Stylus Support');

  String get invertedStylusSupportDesc => _t({
        'es': 'Gira el lápiz para cambiar al instante al modo borrador de precisión',
        'de': 'Stift umdrehen, um sofort in den Präzisions-Radiergummi-Modus zu wechseln',
        'fr': 'Retournez le stylet pour passer instantanément en mode gomme de précision',
        'ja': 'ペンを反転させて高精度消しゴムモードへ瞬時に切り替え',
        'zh': '将电磁笔反转即可秒切至精准橡皮擦模式',
      }, 'Flip active pen to instantly switch to precision eraser mode');

  // --- Export Defaults Sheet Strings ---
  String get quality => _t({
        'es': 'Calidad',
        'de': 'Qualität',
        'fr': 'Qualité',
        'ja': '品質',
        'zh': '画质',
      }, 'Quality');

  String get maxSizeLongSide => _t({
        'es': 'Tamaño máximo (lado largo)',
        'de': 'Max. Größe (lange Kante)',
        'fr': 'Taille max (bord long)',
        'ja': '最大サイズ（長辺）',
        'zh': '最大边长（长边）',
      }, 'Max size (long side)');

  String get sizeOriginal => _t({
        'es': 'Original',
        'de': 'Original',
        'fr': 'Original',
        'ja': 'オリジナル',
        'zh': '原始尺寸',
      }, 'Original');

  String get c2paContentCredentials => _t({
        'es': 'Credenciales de contenido C2PA',
        'de': 'C2PA-Inhaltsnachweise',
        'fr': 'Identifiants de contenu C2PA',
        'ja': 'C2PA コンテンツクレデンシャル',
        'zh': 'C2PA 内容凭据',
      }, 'C2PA Content Credentials');

  String get c2paDesc => _t({
        'es': 'Firma la procedencia de la imagen criptográficamente con Ed25519 en local',
        'de': 'Signiert die Bildprovenienz offline kryptografisch mit Ed25519',
        'fr': 'Signe cryptographiquement la provenance de l\'image hors ligne avec Ed25519',
        'ja': 'Ed25519で画像の出所をオフラインで暗号署名',
        'zh': '通过Ed25519离线对图像来源进行密码学签名',
      }, 'Cryptographically signs image provenance offline with Ed25519');

  // --- Privacy & AI Sheet Strings ---
  String get onDeviceAiProcessing => _t({
        'es': 'Procesamiento de IA en el dispositivo',
        'de': 'On-Device KI-Verarbeitung',
        'fr': 'Traitement de l\'IA sur l\'appareil',
        'ja': 'デバイス内AI処理',
        'zh': '设备端本地AI处理',
      }, 'On-device AI processing');

  String get onDeviceAiProcessingDesc => _t({
        'es': 'Habilita máscaras inteligentes locales (Sujeto/Cielo) con Depth Anything y U2Net. 100% en dispositivo, cero telemetría.',
        'de': 'Ermöglicht lokale intelligente Maskierung (Motiv/Himmel) über Depth Anything & U2Net. 100% auf dem Gerät, null Telemetrie.',
        'fr': 'Active le masquage intelligent local (Sujet/Ciel) via Depth Anything et U2Net. 100% sur l\'appareil, zéro télémétrie.',
        'ja': 'Depth AnythingとU2Netによるローカル高度マスキング（被写体/空を選択）を有効化。100%端末内処理、テレメトリゼロ。',
        'zh': '启用基于Depth Anything与U2Net的本地智能蒙版（主体/天空选区）。100%设备端运行，零遥测。',
      }, 'Enables local intelligent masking (Select Subject/Sky) via Depth Anything & U2Net. 100% offline, zero telemetry.');

  String get aiModelsAndNeuralRuntimes => _t({
        'es': 'Modelos de IA y entornos neuronales',
        'de': 'KI-Modelle & Neuronale Runtimes',
        'fr': 'Modèles d\'IA et moteurs neuronaux',
        'ja': 'AIモデル & ニューラルランタイム',
        'zh': 'AI模型与神经计算运行时',
      }, 'AI Models & Neural Runtimes');

  String get aiModelsAndNeuralRuntimesDesc => _t({
        'es': 'Administra el entorno ONNX, pesos de modelos y aceleración por hardware',
        'de': 'ONNX-Runtime, Modellgewichte und Inferenz-Hardware verwalten',
        'fr': 'Gérez le runtime ONNX, les poids des modèles et l\'accélération matérielle',
        'ja': 'ONNXランタイム、モデル重み、推論ハードウェアを管理',
        'zh': '管理ONNX运行时、模型权重与硬件加速',
      }, 'Manage ONNX runtime, model weights, and inference hardware');

  // --- About Sheet Strings ---
  String get appOverviewAndPhilosophy => _t({
        'es': 'Visión general y filosofía',
        'de': 'App-Übersicht & Philosophie',
        'fr': 'Présentation et philosophie',
        'ja': 'アプリ概要と哲学',
        'zh': '应用概览与理念',
      }, 'App Overview & Philosophy');

  String get developersAndMaintainers => _t({
        'es': 'Desarrolladores y mantenedores',
        'de': 'Entwickler & Maintainer',
        'fr': 'Développeurs et mainteneurs',
        'ja': '開発者とメンテナー',
        'zh': '开发者与维护者',
      }, 'Developers & Maintainers');

  String get openSourceLicenses => _t({
        'es': 'Licencias de código abierto',
        'de': 'Open-Source-Lizenzen',
        'fr': 'Licences open source',
        'ja': 'オープンソースライセンス',
        'zh': '开源许可证',
      }, 'Open-Source Licenses');

  String get recent => _t({
        'es': 'Recientes',
        'de': 'Zuletzt',
        'fr': 'Récents',
        'ja': '最近の項目',
        'zh': '最近',
      }, 'Recent');

  String get tryAgain => _t({
        'es': 'Reintentar',
        'de': 'Erneut versuchen',
        'fr': 'Réessayer',
        'ja': '再試行',
        'zh': '重试',
      }, 'Try again');

  String get couldNotOpenPhoto => _t({
        'es': 'No se pudo abrir esta foto',
        'de': 'Foto konnte nicht geöffnet werden',
        'fr': 'Impossible d\'ouvrir cette photo',
        'ja': 'この写真を開けませんでした',
        'zh': '无法打开此照片',
      }, 'Could not open this photo');

  String get preparingShare => _t({
        'es': 'Preparando para compartir…',
        'de': 'Freigabe wird vorbereitet…',
        'fr': 'Préparation du partage…',
        'ja': '共有を準備中…',
        'zh': '正在准备分享…',
      }, 'Preparing share…');

  String selectedCount(int count) {
    switch (locale.languageCode) {
      case 'es':
        return '$count seleccionado(s)';
      case 'de':
        return '$count ausgewählt';
      case 'fr':
        return '$count sélectionné(s)';
      case 'ja':
        return '$count 項目を選択';
      case 'zh':
        return '已选择 $count 项';
      default:
        return '$count selected';
    }
  }

  String syncedSettings(int count) {
    switch (locale.languageCode) {
      case 'es':
        return 'Ajustes sincronizados con $count foto(s)';
      case 'de':
        return 'Einstellungen mit $count Foto(s) synchronisiert';
      case 'fr':
        return 'Paramètres synchronisés avec $count photo(s)';
      case 'ja':
        return '$count 枚の写真に設定を同期しました';
      case 'zh':
        return '已将设置同步到 $count 张照片';
      default:
        return 'Synced settings to $count photo(s)';
    }
  }

  String appliedSettings(int count) {
    switch (locale.languageCode) {
      case 'es':
        return 'Ajustes aplicados a $count foto(s)';
      case 'de':
        return 'Einstellungen auf $count Foto(s) angewendet';
      case 'fr':
        return 'Paramètres appliqués à $count photo(s)';
      case 'ja':
        return '$count 枚の写真に設定を適用しました';
      case 'zh':
        return '已将设置应用到 $count 张照片';
      default:
        return 'Applied settings to $count photo(s)';
    }
  }

  // --- Lightroom Master Tabs & Categories ---
  String get light => _t({
        'es': 'Luz',
        'de': 'Licht',
        'fr': 'Lumière',
        'ja': 'ライト',
        'zh': '光效',
      }, 'Light');

  String get color => _t({
        'es': 'Color',
        'de': 'Farbe',
        'fr': 'Couleur',
        'ja': 'カラー',
        'zh': '色彩',
      }, 'Color');

  String get effects => _t({
        'es': 'Efectos',
        'de': 'Effekte',
        'fr': 'Effets',
        'ja': '効果',
        'zh': '效果',
      }, 'Effects');

  String get detail => _t({
        'es': 'Detalle',
        'de': 'Details',
        'fr': 'Détails',
        'ja': 'ディテール',
        'zh': '细节',
      }, 'Detail');

  String get lightAndColor => _t({
        'es': 'Luz y color',
        'de': 'Licht & Farbe',
        'fr': 'Lumière et couleur',
        'ja': 'ライト & カラー',
        'zh': '光效与色彩',
      }, 'Light & Color');

  String get effectsAndDetail => _t({
        'es': 'Efectos y detalle',
        'de': 'Effekte & Details',
        'fr': 'Effets et détails',
        'ja': '効果 & ディテール',
        'zh': '效果与细节',
      }, 'Effects & Detail');

  String get cropAndGeometry => _t({
        'es': 'Recorte y geometría',
        'de': 'Zuschneiden & Geometrie',
        'fr': 'Recadrage et géométrie',
        'ja': '切り抜き & ジオメトリ',
        'zh': '裁切与几何',
      }, 'Crop & Geometry');

  String get proTools => _t({
        'es': 'Herramientas Pro',
        'de': 'Profi-Werkzeuge',
        'fr': 'Outils Pro',
        'ja': 'プロツール',
        'zh': '专业工具',
      }, 'Pro Tools');

  String get looksAndPresets => _t({
        'es': 'Estilos y ajustes preestablecidos',
        'de': 'Looks & Vorgaben',
        'fr': 'Styles et paramètres prédéfinis',
        'ja': 'スタイル & プリセット',
        'zh': '外观与预设',
      }, 'Looks & Presets');

  String get masks => _t({
        'es': 'Máscaras',
        'de': 'Masken',
        'fr': 'Masques',
        'ja': 'マスク',
        'zh': '蒙版',
      }, 'Masks');

  String get plugins => _t({
        'es': 'Plugins',
        'de': 'Plugins',
        'fr': 'Extensions',
        'ja': 'プラグイン',
        'zh': '插件',
      }, 'Plugins');

  // --- Editor Actions & Tooltips ---
  String get discardChanges => _t({
        'es': 'Descartar cambios',
        'de': 'Änderungen verwerfen',
        'fr': 'Ignorer les modifications',
        'ja': '変更を破棄',
        'zh': '放弃更改',
      }, 'Discard changes');

  String get applyChanges => _t({
        'es': 'Aplicar cambios',
        'de': 'Änderungen anwenden',
        'fr': 'Appliquer les modifications',
        'ja': '変更を適用',
        'zh': '应用更改',
      }, 'Apply changes');

  String get undo => _t({
        'es': 'Deshacer',
        'de': 'Rückgängig',
        'fr': 'Annuler',
        'ja': '元に戻す',
        'zh': '撤消',
      }, 'Undo');

  String get redo => _t({
        'es': 'Rehacer',
        'de': 'Wiederholen',
        'fr': 'Rétablir',
        'ja': 'やり直す',
        'zh': '重做',
      }, 'Redo');

  String get autoTone => _t({
        'es': 'Tono automático',
        'de': 'Automatischer Farbton',
        'fr': 'Tonalité automatique',
        'ja': '自動補正',
        'zh': '自动色调',
      }, 'Auto Tone');

  String get holdToCompare => _t({
        'es': 'Mantener para comparar',
        'de': 'Zum Vergleichen gedrückt halten',
        'fr': 'Maintenir pour comparer',
        'ja': '長押しで比較',
        'zh': '长按对比',
      }, 'Hold to compare');

  String get wiper => _t({
        'es': 'Cortinilla',
        'de': 'Wischer',
        'fr': 'Volet',
        'ja': 'ワイパー',
        'zh': '擦除',
      }, 'Wiper');

  String get splitCompare => _t({
        'es': 'División A/D',
        'de': 'V/N-Teilung',
        'fr': 'Scinder A/A',
        'ja': '前/後 分割',
        'zh': '前/后分屏',
      }, 'B/A Split');

  String get previousPhoto => _t({
        'es': 'Foto anterior',
        'de': 'Vorheriges Foto',
        'fr': 'Photo précédente',
        'ja': '前の写真',
        'zh': '上一张照片',
      }, 'Previous photo');

  String get nextPhoto => _t({
        'es': 'Foto siguiente',
        'de': 'Nächstes Foto',
        'fr': 'Photo suivante',
        'ja': '次の写真',
        'zh': '下一张照片',
      }, 'Next photo');

  String get wiperCompare => _t({
        'es': 'Comparación dividida',
        'de': 'Wischvergleich teilen',
        'fr': 'Comparaison par balayage',
        'ja': 'ワイパー分割比較',
        'zh': '滑动分屏对比',
      }, 'Split curtain wiper compare');

  String get exposureAssist => _t({
        'es': 'Asistente de exposición',
        'de': 'Belichtungsassistent',
        'fr': 'Assistant d\'exposition',
        'ja': '露出アシスト',
        'zh': '曝光辅助',
      }, 'Exposure assist zebras & false color');

  String get softProofing => _t({
        'es': 'Prueba en pantalla',
        'de': 'Softproof',
        'fr': 'Épreuvage écran',
        'ja': 'ソフトプルーフ',
        'zh': '软打样',
      }, 'Soft proofing & print simulation');

  String get historyAndBranches => _t({
        'es': 'Historial y ramas',
        'de': 'Verlauf & Verzweigungen',
        'fr': 'Historique et branches',
        'ja': '編集履歴 & 分岐',
        'zh': '历史记录与分支',
      }, 'Edit history & branches');

  // --- Selection & Batch Actions ---
  String get export => _t({
        'es': 'Exportar',
        'de': 'Exportieren',
        'fr': 'Exporter',
        'ja': '書き出し',
        'zh': '导出',
      }, 'Export');

  String get exporting => _t({
        'es': 'Exportando…',
        'de': 'Exportieren…',
        'fr': 'Exportation…',
        'ja': '書き出し中…',
        'zh': '正在导出…',
      }, 'Exporting…');

  String get copyEdits => _t({
        'es': 'Copiar ediciones',
        'de': 'Bearbeitungen kopieren',
        'fr': 'Copier les modifications',
        'ja': '編集内容をコピー',
        'zh': '复制编辑',
      }, 'Copy edits');

  String get paste => _t({
        'es': 'Pegar',
        'de': 'Einfügen',
        'fr': 'Coller',
        'ja': '貼り付け',
        'zh': '粘贴',
      }, 'Paste');

  String get syncEdits => _t({
        'es': 'Sincronizar ediciones',
        'de': 'Bearbeitungen synchronisieren',
        'fr': 'Synchroniser les modifications',
        'ja': '編集内容を同期',
        'zh': '同步编辑',
      }, 'Sync edits');

  String get virtualCopy => _t({
        'es': 'Copia virtual',
        'de': 'Virtuelle Kopie',
        'fr': 'Copie virtuelle',
        'ja': '仮想コピー',
        'zh': '虚拟副本',
      }, 'Virtual copy');

  String get hdrMerge => _t({
        'es': 'Fusión HDR',
        'de': 'HDR-Zusammenführung',
        'fr': 'Fusion HDR',
        'ja': 'HDR結合',
        'zh': 'HDR合并',
      }, 'HDR Merge');

  // --- Asset Management ---
  String get colorLabels => _t({
        'es': 'Etiquetas de color',
        'de': 'Farbetiketten',
        'fr': 'Libellés de couleur',
        'ja': 'カラーラベル',
        'zh': '颜色标签',
      }, 'Color Labels');

  String get keywords => _t({
        'es': 'Palabras clave',
        'de': 'Stichwörter',
        'fr': 'Mots-clés',
        'ja': 'キーワード',
        'zh': '关键字',
      }, 'Keywords');

  String get addKeyword => _t({
        'es': 'Añadir palabra clave',
        'de': 'Stichwort hinzufügen',
        'fr': 'Ajouter un mot-clé',
        'ja': 'キーワードを追加',
        'zh': '添加关键字',
      }, 'Add keyword');

  String get clearLabel => _t({
        'es': 'Borrar etiqueta',
        'de': 'Etikett löschen',
        'fr': 'Effacer le libellé',
        'ja': 'ラベルを消去',
        'zh': '清除标签',
      }, 'Clear label');

  // --- Soft Proofing & Print ---
  String get proofProfile => _t({
        'es': 'Perfil de prueba',
        'de': 'Proof-Profil',
        'fr': 'Profil d\'épreuve',
        'ja': 'プルーフプロファイル',
        'zh': '打样配置文件',
      }, 'Proof Profile');

  String get renderingIntent => _t({
        'es': 'Propósito de reproducción',
        'de': 'Renderpriorität',
        'fr': 'Mode de rendu',
        'ja': 'レンダリングインテント',
        'zh': '渲染意图',
      }, 'Rendering Intent');

  String get simulatePaperAndInk => _t({
        'es': 'Simular papel y tinta',
        'de': 'Papier & Tinte simulieren',
        'fr': 'Simuler le papier et l\'encre',
        'ja': '紙とインクのシミュレーション',
        'zh': '模拟纸张和墨水',
      }, 'Simulate Paper & Ink');

  String get gamutWarning => _t({
        'es': 'Aviso de gama',
        'de': 'Farbumfang-Warnung',
        'fr': 'Avertissement de gamme',
        'ja': '色域警告',
        'zh': '色域警告',
      }, 'Gamut Warning (Clip Overlay)');

  String get histogram => _t({
        'es': 'Histograma',
        'de': 'Histogramm',
        'fr': 'Histogramme',
        'ja': 'ヒストグラム',
        'zh': '直方图',
      }, 'Histogram');

  // --- Mask Controls ---
  String get maskBrush => _t({
        'es': 'Pincel',
        'de': 'Pinsel',
        'fr': 'Pinceau',
        'ja': 'ブラシ',
        'zh': '画笔',
      }, 'Brush');

  String get maskLinearGradient => _t({
        'es': 'Gradiente lineal',
        'de': 'Linearer Verlauf',
        'fr': 'Dégradé linéaire',
        'ja': '線形グラデーション',
        'zh': '线性渐变',
      }, 'Linear Gradient');

  String get maskRadialGradient => _t({
        'es': 'Gradiente radial',
        'de': 'Radialer Verlauf',
        'fr': 'Dégradé radial',
        'ja': '円グラデーション',
        'zh': '径向渐变',
      }, 'Radial Gradient');

  String get maskSubject => _t({
        'es': 'Sujeto',
        'de': 'Motiv',
        'fr': 'Sujet',
        'ja': '被写体',
        'zh': '主体',
      }, 'Subject');

  String get maskSky => _t({
        'es': 'Cielo',
        'de': 'Himmel',
        'fr': 'Ciel',
        'ja': '空',
        'zh': '天空',
      }, 'Sky');

  String get maskLuminance => _t({
        'es': 'Luminancia',
        'de': 'Helligkeit',
        'fr': 'Luminance',
        'ja': '輝度',
        'zh': '亮度',
      }, 'Luminance');

  String get maskColorRange => _t({
        'es': 'Rango de color',
        'de': 'Farbebereich',
        'fr': 'Plage de couleurs',
        'ja': '色域',
        'zh': '颜色范围',
      }, 'Color Range');

  String get maskAutoBrush => _t({
        'es': 'Pincel automático',
        'de': 'Automatischer Pinsel',
        'fr': 'Pinceau automatique',
        'ja': '自動ブラシ',
        'zh': '自动画笔',
      }, 'Auto Brush');

  String get maskDepthRange => _t({
        'es': 'Rango de profundidad',
        'de': 'Tiefenbereich',
        'fr': 'Plage de profondeur',
        'ja': '深度範囲',
        'zh': '深度范围',
      }, 'Depth Range');

  String get maskBackground => _t({
        'es': 'Fondo',
        'de': 'Hintergrund',
        'fr': 'Arrière-plan',
        'ja': '背景',
        'zh': '背景',
      }, 'Background');

  String get maskPersonFace => _t({
        'es': 'Rostro',
        'de': 'Gesicht',
        'fr': 'Visage',
        'ja': '顔',
        'zh': '面部',
      }, 'Face');

  String get maskPersonSkin => _t({
        'es': 'Piel',
        'de': 'Haut',
        'fr': 'Peau',
        'ja': '肌',
        'zh': '皮肤',
      }, 'Skin');

  String get maskPersonHair => _t({
        'es': 'Cabello',
        'de': 'Haare',
        'fr': 'Cheveux',
        'ja': '髪',
        'zh': '头发',
      }, 'Hair');

  String get maskObject => _t({
        'es': 'Objeto',
        'de': 'Objekt',
        'fr': 'Objet',
        'ja': '被写体/オブジェクト',
        'zh': '物体',
      }, 'Object');

  String get maskNoPhotoRefine => _t({
        'es': 'No hay foto cargada para refinar máscara',
        'de': 'Kein Foto zum Verfeinern der Maske geladen',
        'fr': 'Aucune photo chargée pour affiner le masque',
        'ja': 'マスクを洗練する写真が読み込まれていません',
        'zh': '没有加载照片来细化蒙版',
      }, 'No photo loaded to refine mask');

  String get maskSampleLuminance => _t({
        'es': 'Toca la foto para muestrear banda de luminancia',
        'de': 'Foto antippen, um Helligkeitsband zu probieren',
        'fr': 'Touchez la photo pour échantillonner la bande de luminance',
        'ja': '写真をタップして輝度帯をサンプリング',
        'zh': '点按照片采样亮度带',
      }, 'Tap photo to sample luminance band');

  String get maskSampleColor => _t({
        'es': 'Toca la foto para muestrear color objetivo',
        'de': 'Foto antippen, um Ziel-Farbe zu probieren',
        'fr': 'Touchez la photo pour échantillonner la couleur cible',
        'ja': '写真をタップして対象色をサンプリング',
        'zh': '点按照片采样目标颜色',
      }, 'Tap photo to sample target color');

  String get maskAISegmentationFailed => _t({
        'es': 'Segmentación IA falló; usando máscara de sujeto de respaldo',
        'de': 'KI-Segmentierung fehlgeschlagen; Fallback-Motivmaske',
        'fr': 'Segmentation IA échouée ; masque de sujet de secours',
        'ja': 'AIセグメンテーションに失敗; フォールバック被写体マスク',
        'zh': 'AI 分割失败; 使用回退主体蒙版',
      }, 'AI segmentation failed; using fallback subject mask');

  String get maskFaceDetectionFailed => _t({
        'es': 'Detección de rostro falló; usando máscara de rostro de respaldo',
        'de': 'Gesichtserkennung fehlgeschlagen; Fallback-Gesichtsmaske',
        'fr': 'Détection de visage échouée ; masque de visage de secours',
        'ja': '顔検出に失敗; フォールバック顔マスク',
        'zh': '人脸检测失败; 使用回退人脸蒙版',
      }, 'Face detection failed; using fallback face mask');

  String get maskNoPhotoDepth => _t({
        'es': 'No hay foto cargada para extraer profundidad',
        'de': 'Kein Foto zur Tiefenextraktion geladen',
        'fr': 'Aucune photo chargée pour extraire la profondeur',
        'ja': '深度を抽出する写真が読み込まれていません',
        'zh': '没有加载照片来提取深度',
      }, 'No photo loaded for depth extraction');

  String get maskDepthLoaded => _t({
        'es': 'Máscara de profundidad retrato cargada',
        'de': 'Eingebettete Porträt-Tiefemaske geladen',
        'fr': 'Masque de profondeur portrait chargé',
        'ja': 'ポートレート深度マスクを読み込みました',
        'zh': '已加载嵌入人像深度蒙版',
      }, 'Loaded embedded portrait depth mask');

  String maskDepthGenerated(String modelName) {
    switch (locale.languageCode) {
      case 'es':
        return 'Máscara de profundidad IA neural generada vía $modelName';
      case 'de':
        return 'KI-Neural-Tiefemaske via $modelName generiert';
      case 'fr':
        return 'Masque de profondeur neural IA généré via $modelName';
      case 'ja':
        return 'AI ニューラル深度マスクを $modelName で生成';
      case 'zh':
        return '通过 $modelName 生成的 AI 神经深度蒙版';
      default:
        return 'Generated AI neural depth mask via $modelName';
    }
  }

  String get maskDepthFailed => _t({
        'es': 'No se pudo generar máscara de profundidad',
        'de': 'Tiefemaske konnte nicht generiert werden',
        'fr': 'Impossible de générer le masque de profondeur',
        'ja': '深度マスクを生成できませんでした',
        'zh': '无法生成深度蒙版',
      }, 'Could not generate depth mask');

  String get maskShadows => _t({
        'es': 'Sombras',
        'de': 'Schatten',
        'fr': 'Ombres',
        'ja': 'シャドウ',
        'zh': '阴影',
      }, 'Shadows');

  String get maskMidtones => _t({
        'es': 'Medios tonos',
        'de': 'Mitteltöne',
        'fr': 'Mi-teintes',
        'ja': 'ミッドトーン',
        'zh': '中间调',
      }, 'Midtones');

  String get maskHighlights => _t({
        'es': 'Altas luces',
        'de': 'Lichter',
        'fr': 'Lumières',
        'ja': 'ハイライト',
        'zh': '高光',
      }, 'Highlights');

  // --- Geometry Controls ---
  String get geometryNoPhotoStraighten => _t({
        'es': 'No hay foto cargada para auto-alineación',
        'de': 'Kein Foto zum Auto-Geradeziehen geladen',
        'fr': 'Aucune photo chargée pour l\'auto-redressage',
        'ja': '自動傾き補正する写真が読み込まれていません',
        'zh': '没有加载照片来自动矫正',
      }, 'No photo loaded for auto-straighten');

  String get geometryHorizonStraight => _t({
        'es': 'El horizonte ya está recto',
        'de': 'Horizont ist bereits gerade',
        'fr': 'L\'horizon est déjà droit',
        'ja': '地平線はすでに水平です',
        'zh': '地平线已经是水平的',
      }, 'Horizon is already straight');

  String geometryStraightenFailed(String e) {
    switch (locale.languageCode) {
      case 'es':
        return 'Auto-alineación falló: $e';
      case 'de':
        return 'Auto-Geradeziehen fehlgeschlagen: $e';
      case 'fr':
        return 'Auto-redressage échoué : $e';
      case 'ja':
        return '自動傾き補正に失敗: $e';
      case 'zh':
        return '自动矫正失败: $e';
      default:
        return 'Auto-straighten failed: $e';
    }
  }

  String get geometryNoPhotoUpright => _t({
        'es': 'No hay foto cargada para auto-enderezado',
        'de': 'Kein Foto zum Auto-Ausrichten geladen',
        'fr': 'Aucune photo chargée pour l\'auto-alignement',
        'ja': '自動整列する写真が読み込まれていません',
        'zh': '没有加载照片来自动对齐',
      }, 'No photo loaded for auto-upright');

  String get geometryAlreadyAligned => _t({
        'es': 'La geometría ya está alineada',
        'de': 'Geometrie ist bereits ausgerichtet',
        'fr': 'La géométrie est déjà alignée',
        'ja': '幾何はすでに配置されています',
        'zh': '几何已经是对齐的',
      }, 'Geometry is already aligned');

  String geometryUprightFailed(String e) {
    switch (locale.languageCode) {
      case 'es':
        return 'Auto-enderezado falló: $e';
      case 'de':
        return 'Auto-Ausrichten fehlgeschlagen: $e';
      case 'fr':
        return 'Auto-alignement échoué : $e';
      case 'ja':
        return '自動整列に失敗: $e';
      case 'zh':
        return '自动对齐失败: $e';
      default:
        return 'Auto-upright failed: $e';
    }
  }

  String get geometryNoPhotoFrame => _t({
        'es': 'No hay foto cargada para auto-encuadre',
        'de': 'Kein Foto zum Auto-Framen geladen',
        'fr': 'Aucune photo chargée pour l\'auto-cadrage',
        'ja': '自動フレーミングする写真が読み込まれていません',
        'zh': '没有加载照片来自动构图',
      }, 'No photo loaded for auto-frame');

  String get geometryNoSubject => _t({
        'es': 'No se detectó sujeto distinto para encuadrar',
        'de': 'Kein eindeutiges Motiv für Framing erkannt',
        'fr': 'Aucun sujet distinct détecté pour le cadrage',
        'ja': 'フレーミングする明確な被写体が検出されません',
        'zh': '未检测到用于构图的明确主体',
      }, 'No distinct subject detected to frame');

  String geometryFrameFailed(String e) {
    switch (locale.languageCode) {
      case 'es':
        return 'Auto-encuadre falló: $e';
      case 'de':
        return 'Auto-Framen fehlgeschlagen: $e';
      case 'fr':
        return 'Auto-cadrage échoué : $e';
      case 'ja':
        return '自動フレーミングに失敗: $e';
      case 'zh':
        return '自动构图失败: $e';
      default:
        return 'Auto-frame failed: $e';
    }
  }

  String get geometryFlipLeft => _t({
        'es': 'Izquierda',
        'de': 'Links',
        'fr': 'Gauche',
        'ja': '左',
        'zh': '左',
      }, 'Left');

  String get geometryFlipRight => _t({
        'es': 'Derecha',
        'de': 'Rechts',
        'fr': 'Droite',
        'ja': '右',
        'zh': '右',
      }, 'Right');

  String get geometryFlipH => _t({
        'es': 'Voltear H',
        'de': 'Spiegeln H',
        'fr': 'Retourner H',
        'ja': '水平反転',
        'zh': '水平翻转',
      }, 'Flip H');

  String get geometryFlipV => _t({
        'es': 'Voltear V',
        'de': 'Spiegeln V',
        'fr': 'Retourner V',
        'ja': '垂直反転',
        'zh': '垂直翻转',
      }, 'Flip V');

  // --- Retouch Controls ---
  String get retouchResetSource => _t({
        'es': 'Restablecer origen',
        'de': 'Quelle zurücksetzen',
        'fr': 'Réinitialiser la source',
        'ja': 'ソースをリセット',
        'zh': '重置源',
      }, 'Reset Source');

  String get retouchHeal => _t({
        'es': 'Sanar',
        'de': 'Heilen',
        'fr': 'Corriger',
        'ja': '修復',
        'zh': '修复',
      }, 'Heal');

  String get retouchClone => _t({
        'es': 'Clonar',
        'de': 'Klonen',
        'fr': 'Cloner',
        'ja': 'クローン',
        'zh': '克隆',
      }, 'Clone');

  String get retouchFindSource => _t({
        'es': 'Buscar origen',
        'de': 'Quelle finden',
        'fr': 'Trouver source',
        'ja': 'ソース検索',
        'zh': '查找源',
      }, 'Find Source');

  String get retouchFindBetterSource => _t({
        'es': 'Mejor origen',
        'de': 'Bessere Quelle',
        'fr': 'Meilleure source',
        'ja': '別のソース',
        'zh': '更好源点',
      }, 'Find Better Source');

  String get retouchRedEyeSpotPlus => _t({
        'es': 'Ojos rojos +',
        'de': 'Rote Augen +',
        'fr': 'Yeux rouges +',
        'ja': '赤目補正 +',
        'zh': '红眼 +',
      }, 'Red Eye +');

  String get retouchDetectDust => _t({
        'es': 'Detectar polvo',
        'de': 'Staub erkennen',
        'fr': 'Détecter poussière',
        'ja': 'ホコリ検出',
        'zh': '检测灰尘',
      }, 'Detect Dust');

  String get retouchDetectBlemishes => _t({
        'es': 'Detectar manchas',
        'de': 'Flecken erkennen',
        'fr': 'Détecter défauts',
        'ja': 'シミ検出',
        'zh': '检测瑕疵',
      }, 'Detect Blemishes');

  String get maskRefineEdges => _t({
        'es': 'Refinar bordes',
        'de': 'Kanten verfeinern',
        'fr': 'Affiner les bords',
        'ja': '境界を微調整',
        'zh': '优化边缘',
      }, 'Refine Edges');

  String get exportPresets => _t({
        'es': 'Ajustes de exportación',
        'de': 'Export-Vorgaben',
        'fr': 'Préréglages d’export',
        'ja': '書き出しプリセット',
        'zh': '导出预设',
      }, 'Export Presets');

  String get uprightOff => _t({
        'es': 'Desactivado',
        'de': 'Aus',
        'fr': 'Désactivé',
        'ja': 'オフ',
        'zh': '关闭',
      }, 'Off');

  String get uprightAuto => _t({
        'es': 'Auto',
        'de': 'Auto',
        'fr': 'Auto',
        'ja': '自動',
        'zh': '自动',
      }, 'Auto');

  String get uprightGuided => _t({
        'es': 'Guiado',
        'de': 'Geführt',
        'fr': 'Avec repères',
        'ja': 'ガイド付き',
        'zh': '参考线',
      }, 'Guided');

  String get uprightLevel => _t({
        'es': 'Nivel',
        'de': 'Ebene',
        'fr': 'Niveau',
        'ja': '水平',
        'zh': '水平',
      }, 'Level');

  String get uprightVertical => _t({
        'es': 'Vertical',
        'de': 'Vertikal',
        'fr': 'Vertical',
        'ja': '垂直',
        'zh': '垂直',
      }, 'Vertical');

  String get uprightFull => _t({
        'es': 'Completo',
        'de': 'Voll',
        'fr': 'Complet',
        'ja': 'フル',
        'zh': '完全',
      }, 'Full');

  String get settingsXmpSidecar => _t({
        'es': 'Sidecar XMP automático',
        'de': 'Automatisches XMP-Sidecar',
        'fr': 'Sidecar XMP automatique',
        'ja': 'XMPサイドカー自動保存',
        'zh': '自动 XMP 附属文件',
      }, 'Auto XMP Sidecar');

  String get settingsXmpSidecarDesc => _t({
        'es': 'Guardar ediciones no destructivas en archivos .xmp',
        'de': 'Nicht-destruktive Bearbeitungen in .xmp-Dateien speichern',
        'fr': 'Enregistrer les retouches dans des fichiers .xmp',
        'ja': '非破壊編集を .xmp ファイルに保存します',
        'zh': '将无损编辑保存为 .xmp 附属文件',
      }, 'Write non-destructive edits to .xmp sidecars');

  String get retouchSkinSmooth => _t({
        'es': 'Suavizar piel',
        'de': 'Haut glätten',
        'fr': 'Lisser la peau',
        'ja': '美肌',
        'zh': '平滑皮肤',
      }, 'Smooth');

  String get retouchEyeBrighten => _t({
        'es': 'Iluminar ojos',
        'de': 'Augen aufhellen',
        'fr': 'Éclaircir les yeux',
        'ja': '瞳を明るく',
        'zh': '亮眼',
      }, 'Eyes');

  String get retouchTeethWhiten => _t({
        'es': 'Blanquear dientes',
        'de': 'Zähne aufhellen',
        'fr': 'Blanchir les dents',
        'ja': '歯を白く',
        'zh': '美白牙齿',
      }, 'Teeth');

  String get retouchRemove => _t({
        'es': 'Eliminar',
        'de': 'Entfernen',
        'fr': 'Supprimer',
        'ja': '削除',
        'zh': '移除',
      }, 'Remove');

  String get retouchFill => _t({
        'es': 'Rellenar',
        'de': 'Füllen',
        'fr': 'Remplir',
        'ja': '塗りつぶし',
        'zh': '填充',
      }, 'Fill');

  String get retouchSpotSettings => _t({
        'es': 'Ajustes del punto',
        'de': 'Punkteinstellungen',
        'fr': 'Paramètres du point',
        'ja': 'スポット設定',
        'zh': '点位设置',
      }, 'Spot Settings');

  String get retouchDeletePatch => _t({
        'es': 'Eliminar parche',
        'de': 'Patch löschen',
        'fr': 'Supprimer le correctif',
        'ja': 'パッチを削除',
        'zh': '删除补丁',
      }, 'Delete Patch');

  String get retouchClearAll => _t({
        'es': 'Borrar todo',
        'de': 'Alles löschen',
        'fr': 'Tout effacer',
        'ja': 'すべてクリア',
        'zh': '全部清除',
      }, 'Clear All');

  String get retouchCancel => _t({
        'es': 'Cancelar',
        'de': 'Abbrechen',
        'fr': 'Annuler',
        'ja': 'キャンセル',
        'zh': '取消',
      }, 'Cancel');

  String get retouchSet => _t({
        'es': 'Establecer',
        'de': 'Setzen',
        'fr': 'Définir',
        'ja': '設定',
        'zh': '设置',
      }, 'Set');

  // --- Blur Controls ---
  String get blurDepthAware => _t({
        'es': 'Desenfoque de lente consciente de profundidad',
        'de': 'Tiefenbewusster Objektivunschärfe',
        'fr': 'Flou de lentille conscient de la profondeur',
        'ja': '深度対応レンズぼかし',
        'zh': '深度感知镜头模糊',
      }, 'Depth-Aware Lens Blur');

  String get blurDepthAwareSubtitle => _t({
        'es': 'Campo de profundidad óptico + bokeh consciente del sujeto',
        'de': 'Optische Schärfentiefe + motivbewusstes Bokeh',
        'fr': 'Champ de profondeur optique + bokeh conscient du sujet',
        'ja': '光学被写界深度 + 被写体対応ボケ',
        'zh': '光学景深 + 主体感知博ケ',
      }, 'Optical depth-of-field + subject-aware bokeh');

  String get blurNoPhotoFocus => _t({
        'es': 'No hay foto cargada para colocar enfoque',
        'de': 'Kein Foto zum Fokussieren geladen',
        'fr': 'Aucune photo chargée pour placer la mise au point',
        'ja': '焦点を置く写真が読み込まれていません',
        'zh': '没有加载照片来放置焦点',
      }, 'No photo loaded to place focus');

  String get blurSubjectNotDetected => _t({
        'es': 'Sujeto no detectado — enfoque central aplicado',
        'de': 'Motiv nicht erkannt — Zentraler Fokus angewendet',
        'fr': 'Sujet non détecté — mise au point centrale appliquée',
        'ja': '被写体が検出されません — 中央フォーカスを適用',
        'zh': '未检测到主体 — 已应用中央焦点',
      }, 'Subject not detected — center focus applied');

  String get blurNoSubjectTitle => _t({
        'es': 'No se detectó un sujeto destacado',
        'de': 'Kein eindeutiges Motiv erkannt',
        'fr': 'Aucun sujet principal détecté',
        'ja': '主要な被写体が検出されません',
        'zh': '未检测到突出主体',
      }, 'No Prominent Subject Detected');

  String get blurNoSubjectBody => _t({
        'es': 'No se pudo detectar ningún sujeto o persona destacada en esta imagen. Toca cualquier punto de la foto para fijar el plano focal manualmente.',
        'de': 'In diesem Bild konnte kein klares Motiv oder keine Person erkannt werden. Tippe auf das Foto, um die Fokusebene manuell zu setzen.',
        'fr': 'Aucun sujet ou personne distincte n’a été détecté sur cette image. Touchez la photo pour définir le plan focal manuellement.',
        'ja': 'この画像から明確な被写体や人物を検出できませんでした。写真上の任意の位置をタップして手動でフォーカス面を設定してください。',
        'zh': '未能在此图像中检测到明显的主体或人物。点击照片任意位置即可手动设置焦平面。',
      }, 'No clear subject or person could be detected in this image. Tap anywhere on the photo to set the focus plane manually.');

  String get ok => _t({
        'es': 'Aceptar',
        'de': 'OK',
        'fr': 'OK',
        'ja': 'OK',
        'zh': '确定',
      }, 'OK');

  String get blurReRunSubjectFocus => _t({
        'es': 'Volver a ejecutar enfoque del sujeto',
        'de': 'Motiv-Fokus erneut ausführen',
        'fr': 'Ré-exécuter la mise au point du sujet',
        'ja': '被写体フォーカスを再実行',
        'zh': '重新运行主体对焦',
      }, 'Re-run Subject Focus');

  String get blurDrawLayer => _t({
        'es': 'Dibujar capa de desenfoque',
        'de': 'Unschärfe-Ebene zeichnen',
        'fr': 'Dessiner un calque de flou',
        'ja': 'ぼかしレイヤーを描画',
        'zh': '绘制虚化图层',
      }, 'Draw Blur Layer');

  String get blurSectionLensBlur => _t({
        'es': 'Desenfoque de lente',
        'de': 'Objektivunschärfe',
        'fr': 'Flou de lentille',
        'ja': 'レンズぼかし',
        'zh': '镜头模糊',
      }, 'Lens Blur');

  String get blurSectionBokehShape => _t({
        'es': 'Forma de bokeh y especular',
        'de': 'Bokeh-Form & Spekular',
        'fr': 'Forme de bokeh & spéculaire',
        'ja': 'ボケの形状 & スペキュラー',
        'zh': '博ケ形状 & 高光',
      }, 'Bokeh Shape & Specular');

  String get blurDepthVisualizer => _t({
        'es': 'Visualizador de mapa de profundidad',
        'de': 'Tiefenkarten-Visualisierer',
        'fr': 'Visualiseur de carte de profondeur',
        'ja': '深度マップビジュアライザー',
        'zh': '深度图可视化器',
      }, 'Depth Map Visualizer');

  String get blurDepthVisualizerSubtitle => _t({
        'es': 'Superponer plano focal de color falso y gradiente de profundidad',
        'de': 'Falschfarben-Fokusebene und Tiefengradient überlagern',
        'fr': 'Superposer plan focal en fausses couleurs et gradient de profondeur',
        'ja': '疑似カラーのフォーカス面と深度グラデーションをオーバーレイ',
        'zh': '叠加伪彩色焦平面和深度渐变',
      }, 'Overlay false-color focal plane & depth gradient');

  String get blurFindingSubject => _t({
        'es': 'Buscando sujeto… Por favor espere',
        'de': 'Motiv wird gesucht… Bitte warten',
        'fr': 'Recherche du sujet… Veuillez patienter',
        'ja': '被写体を検出中… しばらくお待ちください',
        'zh': '正在寻找主体… 请稍候',
      }, 'Finding subject… Please wait a moment');

  String blurConfidenceReliable(int pct) => _t({
        'es': '$pct% confiable',
        'de': '$pct% zuverlässig',
        'fr': '$pct% fiable',
        'ja': '$pct% 信頼性',
        'zh': '$pct% 可靠',
      }, '$pct% reliable');

  String get blurConfidenceLow => _t({
        'es': 'Baja confianza de profundidad en esta escena',
        'de': 'Geringes Tiefenvertrauen in dieser Szene',
        'fr': 'Faible confiance de profondeur sur cette scène',
        'ja': 'このシーンの深度信頼度が低いです',
        'zh': '此场景的深度置信度较低',
      }, 'Low depth confidence in this scene');

  String get blurLowConfidence => blurConfidenceLow;

  String get blurSwitchToGradient => _t({
        'es': 'Cambiar a gradiente',
        'de': 'Zu Gradient wechseln',
        'fr': 'Passer au dégradé',
        'ja': 'グラデーションに切り替え',
        'zh': '切换到渐变',
      }, 'Switch to Gradient');

  String get blurRefineBrush => _t({
        'es': 'Pincel de refinamiento de enfoque',
        'de': 'Fokus-Verfeinerungspinsel',
        'fr': 'Pinceau d’affinage de mise au point',
        'ja': 'フォーカス調整ブラシ',
        'zh': '焦点微调画笔',
      }, 'Refine Focus Brush');

  String get blurPortrait85 => _t({
        'es': 'Retrato 85mm f/1.8',
        'de': 'Porträt 85mm f/1.8',
        'fr': 'Portrait 85mm f/1.8',
        'ja': 'ポートレート 85mm f/1.8',
        'zh': '人像 85mm f/1.8',
      }, 'Portrait 85mm f/1.8');

  String get blurStreet35 => _t({
        'es': 'Calle 35mm f/1.4',
        'de': 'Street 35mm f/1.4',
        'fr': 'Rue 35mm f/1.4',
        'ja': 'ストリート 35mm f/1.4',
        'zh': '街头 35mm f/1.4',
      }, 'Street 35mm f/1.4');

  String get blurAnamorphic => _t({
        'es': 'Anamórfico 50mm',
        'de': 'Anamorph 50mm',
        'fr': 'Anamorphique 50mm',
        'ja': 'アナモルフィック 50mm',
        'zh': '变形 50mm',
      }, 'Anamorphic 50mm');

  String get blurVintageSwirl => _t({
        'es': 'Remolino Vintage (Petzval)',
        'de': 'Vintage Swirl (Petzval)',
        'fr': 'Tourbillon Vintage (Petzval)',
        'ja': 'ビンテージスワール (ペッツバール)',
        'zh': '复古旋涡 (匹兹瓦)',
      }, 'Vintage Swirl (Petzval)');

  String get blurCreamyMacro => _t({
        'es': 'Macro Cremoso',
        'de': 'Cremiges Makro',
        'fr': 'Macro crémeux',
        'ja': 'クリーミーマクロ',
        'zh': '柔顺微距',
      }, 'Creamy Macro');

  String get blurUseOpticalGradient => _t({
        'es': 'Usar gradiente óptico',
        'de': 'Optischen Gradienten verwenden',
        'fr': 'Utiliser le gradient optique',
        'ja': '光学グラデーションを使用',
        'zh': '使用光学渐变',
      }, 'Use Optical Gradient');

  String blurSubjectFocusPlaced(int focalPoint, int focalRange) => _t({
        'es': 'Enfoque de sujeto fijado: punto focal $focalPoint%, rango $focalRange%',
        'de': 'Motivfokus gesetzt: Fokuspunkt $focalPoint%, Bereich $focalRange%',
        'fr': 'Mise au point sur le sujet : point focal $focalPoint%, plage $focalRange%',
        'ja': '被写体フォーカス設定完了: フォーカス位置 $focalPoint%、範囲 $focalRange%',
        'zh': '主体对焦完成：焦点 $focalPoint%，范围 $focalRange%',
      }, 'Subject focus placed: focal point $focalPoint%, range $focalRange%');

  // --- Optics Controls ---
  String get opticsRemoveCA => _t({
        'es': 'Eliminar aberración cromática',
        'de': 'Chromatische Aberration entfernen',
        'fr': 'Supprimer l\'aberration chromatique',
        'ja': '色収差を除去',
        'zh': '消除色差',
      }, 'Remove Chromatic Aberration');

  String get opticsRemoveCASubtitle => _t({
        'es': 'Auto-corrección de franjas de color laterales',
        'de': 'Seitliche Farbsäume automatisch korrigieren',
        'fr': 'Correction automatique des franges de couleur latérales',
        'ja': '横方向色フリンジを自動補正',
        'zh': '自动纠正横向色边',
      }, 'Auto-correct lateral color fringing');

  String get opticsEnableProfile => _t({
        'es': 'Habilitar correcciones de perfil',
        'de': 'Profil-Korrekturen aktivieren',
        'fr': 'Activer les corrections de profil',
        'ja': 'プロファイル補正を有効化',
        'zh': '启用配置文件修正',
      }, 'Enable Profile Corrections');

  String get opticsMatchLensProfile => _t({
        'es': 'Coincidir perfil de lente',
        'de': 'Objektivprofil zuordnen',
        'fr': 'Associer un profil d\'objectif',
        'ja': 'レンズプロファイルを一致',
        'zh': '匹配镜头配置文件',
      }, 'Match lens profile');

  String get opticsProfileSubtitle => _t({
        'es': 'Perfiles de distorsión geométrica y viñeteado',
        'de': 'Geometrische Verzerrungs- und Vignettierungsprofile',
        'fr': 'Profils de distorsion géométrique et de vignetage',
        'ja': '幾何歪みとヴィネットプロファイル',
        'zh': '几何畸变和晕影配置文件',
      }, 'Geometric distortion and vignetting profiles');

  // --- Mask Controls: button labels ---
  String get maskNewGroupPlus => _t({
        'es': 'Nuevo grupo +',
        'de': 'Neue Gruppe +',
        'fr': 'Nouveau groupe +',
        'ja': '新しいグループ +',
        'zh': '新建组 +',
      }, 'New Group +');

  String get maskAdd => _t({
        'es': 'Añadir',
        'de': 'Hinzufügen',
        'fr': 'Ajouter',
        'ja': '追加',
        'zh': '添加',
      }, 'Add');

  String get maskSubtract => _t({
        'es': 'Restar',
        'de': 'Subtrahieren',
        'fr': 'Soustraire',
        'ja': '減算',
        'zh': '减去',
      }, 'Subtract');

  String get maskIntersect => _t({
        'es': 'Intersección',
        'de': 'Schneiden',
        'fr': 'Intersection',
        'ja': '交差',
        'zh': '交集',
      }, 'Intersect');

  String get maskPlus => _t({'+': '+'}, '+');

  String get maskMinus => _t({'-': '-'}, '-');

  String get maskIntersectSymbol => _t({'⋂': '⋂'}, '⋂');

  String get maskInvert => _t({
        'es': 'Invertir',
        'de': 'Umkehren',
        'fr': 'Inverser',
        'ja': '反転',
        'zh': '反转',
      }, 'Invert');

  String get maskPaint => _t({
        'es': 'Pintar',
        'de': 'Malen',
        'fr': 'Peindre',
        'ja': 'ペイント',
        'zh': '涂抹',
      }, 'Paint');

  String get maskErase => _t({
        'es': 'Borrar',
        'de': 'Löschen',
        'fr': 'Effacer',
        'ja': '消去',
        'zh': '擦除',
      }, 'Erase');

  String get maskAutoMask => _t({
        'es': 'Máscara automática',
        'de': 'Automatische Maske',
        'fr': 'Masque automatique',
        'ja': '自動マスク',
        'zh': '自动蒙版',
      }, 'Auto Mask');

  String get maskRefineBrush => _t({
        'es': 'Refinar pincel',
        'de': 'Pinsel verfeinern',
        'fr': 'Affiner le pinceau',
        'ja': 'ブラシを洗練',
        'zh': '细化画笔',
      }, 'Refine Brush');

  String get maskRefineEdge => _t({
        'es': 'Refinar borde',
        'de': 'Kante verfeinern',
        'fr': 'Affiner le bord',
        'ja': 'エッジを洗練',
        'zh': '细化边缘',
      }, 'Refine Edge');

  String get maskDuplicate => _t({
        'es': 'Duplicar',
        'de': 'Duplizieren',
        'fr': 'Dupliquer',
        'ja': '複製',
        'zh': '复制',
      }, 'Duplicate');

  String get maskSampleLuma => _t({
        'es': 'Muestreo de luminancia',
        'de': 'Luminanz-Probe',
        'fr': 'Échantillon de luminance',
        'ja': '輝度サンプル',
        'zh': '采样亮度',
      }, 'Sample Luma');

  String get maskClear => _t({
        'es': 'Limpiar',
        'de': 'Löschen',
        'fr': 'Effacer',
        'ja': 'クリア',
        'zh': '清除',
      }, 'Clear');

  String get maskSampleColorBtn => _t({
        'es': 'Muestreo de color',
        'de': 'Farbe probieren',
        'fr': 'Échantillon de couleur',
        'ja': '色サンプル',
        'zh': '采样颜色',
      }, 'Sample Color');

  // --- Geometry Controls: button labels ---
  String get geometryAuto => _t({
        'es': 'Auto',
        'de': 'Auto',
        'fr': 'Auto',
        'ja': '自動',
        'zh': '自动',
      }, 'Auto');

  String get geometryUpright => _t({
        'es': 'Upright',
        'de': 'Upright',
        'fr': 'Upright',
        'ja': 'Upright',
        'zh': 'Upright',
      }, 'Upright');

  String get geometryAutoFrame => _t({
        'es': 'Auto Frame',
        'de': 'Auto Frame',
        'fr': 'Auto Frame',
        'ja': 'Auto Frame',
        'zh': 'Auto Frame',
      }, 'Auto Frame');

  // --- Retouch Controls: button labels ---
  String get retouchHealSpotPlus => _t({
        'es': 'Sanar punto +',
        'de': 'Heilen Punkt +',
        'fr': 'Corriger point +',
        'ja': '修復ポイント +',
        'zh': '修复点 +',
      }, 'Heal Spot +');

  String get retouchCloneSpotPlus => _t({
        'es': 'Clonar punto +',
        'de': 'Klonen Punkt +',
        'fr': 'Cloner point +',
        'ja': 'クローンポイント +',
        'zh': '克隆点 +',
      }, 'Clone Spot +');

  String get retouchSkinSmoothSpotPlus => _t({
        'es': 'Suavizar piel +',
        'de': 'Haut glätten +',
        'fr': 'Lisser la peau +',
        'ja': '美肌 +',
        'zh': '平滑皮肤 +',
      }, 'Smooth +');

  String get retouchEyeBrightenSpotPlus => _t({
        'es': 'Iluminar ojos +',
        'de': 'Augen aufhellen +',
        'fr': 'Éclaircir les yeux +',
        'ja': '瞳を明るく +',
        'zh': '亮眼 +',
      }, 'Eyes +');

  String get retouchTeethWhitenSpotPlus => _t({
        'es': 'Blanquear dientes +',
        'de': 'Zähne aufhellen +',
        'fr': 'Blanchir les dents +',
        'ja': '歯を白く +',
        'zh': '美白牙齿 +',
      }, 'Teeth +');

  // Desktop Menu Strings
  String get fileMenu => _t({
        'es': 'Archivo',
        'de': 'Datei',
        'fr': 'Fichier',
        'ja': 'ファイル',
        'zh': '文件',
      }, 'File');

  String get openPhoto => _t({
        'es': 'Abrir foto…',
        'de': 'Foto öffnen…',
        'fr': 'Ouvrir une photo…',
        'ja': '写真を開く…',
        'zh': '打开照片…',
      }, 'Open Photo…');

  String get exportImage => _t({
        'es': 'Exportar imagen…',
        'de': 'Bild exportieren…',
        'fr': 'Exporter l\'image…',
        'ja': '画像を書き出し…',
        'zh': '导出图像…',
      }, 'Export Image…');

  String get printContactSheet => _t({
        'es': 'Imprimir / Hoja de contactos…',
        'de': 'Drucken / Kontaktabzug…',
        'fr': 'Imprimer / Planche contact…',
        'ja': '印刷 / コンタクトシート…',
        'zh': '打印 / 缩略图索引…',
      }, 'Print / Contact Sheet…');

  String get studioTetheredCapture => _t({
        'es': 'Captura vinculada de estudio…',
        'de': 'Studio-Tethering-Aufnahme…',
        'fr': 'Capture connectée en studio…',
        'ja': 'スタジオ テザー撮影…',
        'zh': '工作室联机拍摄…',
      }, 'Studio Tethered Capture…');

  String get videoColorStudio => _t({
        'es': 'Estudio de color de video…',
        'de': 'Video-Farbkorrektur-Studio…',
        'fr': 'Studio d\'étalonnage vidéo…',
        'ja': 'ビデオ カラースタジオ…',
        'zh': '视频调色工作室…',
      }, 'Video Color Studio…');

  String get closeWindow => _t({
        'es': 'Cerrar ventana',
        'de': 'Fenster schließen',
        'fr': 'Fermer la fenêtre',
        'ja': 'ウィンドウを閉じる',
        'zh': '关闭窗口',
      }, 'Close Window');

  String get editMenu => _t({
        'es': 'Edición',
        'de': 'Bearbeiten',
        'fr': 'Édition',
        'ja': '編集',
        'zh': '编辑',
      }, 'Edit');

  String get copySettings => _t({
        'es': 'Copiar ajustes',
        'de': 'Einstellungen kopieren',
        'fr': 'Copier les paramètres',
        'ja': '設定をコピー',
        'zh': '复制设置',
      }, 'Copy Settings');

  String get pasteSettings => _t({
        'es': 'Pegar ajustes',
        'de': 'Einstellungen einfügen',
        'fr': 'Coller les paramètres',
        'ja': '設定を貼り付け',
        'zh': '粘贴设置',
      }, 'Paste Settings');

  String get viewMenu => _t({
        'es': 'Ver',
        'de': 'Ansicht',
        'fr': 'Affichage',
        'ja': '表示',
        'zh': '视图',
      }, 'View');

  String get exitWiperCompare => _t({
        'es': 'Salir de comparación de cortinilla A/B',
        'de': 'A/B-Wischer-Vergleich beenden',
        'fr': 'Quitter la comparaison avant/après par volet',
        'ja': 'ワイパー比較を終了',
        'zh': '退出卷帘对比',
      }, 'Exit A/B Wiper Compare');

  String get splitCurtainWiperCompare => _t({
        'es': 'Comparación de cortinilla dividida',
        'de': 'Geteilter Wischer-Vergleich',
        'fr': 'Comparaison par volet divisé',
        'ja': '分割ワイパー比較',
        'zh': '卷帘对比',
      }, 'Split Curtain Wiper Compare');

  String get toggleWiperOrientation => _t({
        'es': 'Alternar orientación de cortinilla',
        'de': 'Wischer-Ausrichtung umschalten',
        'fr': 'Changer l\'orientation du volet',
        'ja': 'ワイパー方向を切り替え',
        'zh': '切换卷帘方向',
      }, 'Toggle Wiper Orientation');

  String get resetWiperToCenter => _t({
        'es': 'Restablecer cortinilla al centro',
        'de': 'Wischer auf Mitte zurücksetzen',
        'fr': 'Recentrer le volet',
        'ja': 'ワイパーを中央にリセット',
        'zh': '重置卷帘至中心',
      }, 'Reset Wiper to Center');

  String get exitBeforeAfterSplit => _t({
        'es': 'Salir de vista dividida antes/después',
        'de': 'Vorher/Nachher-Teilung beenden',
        'fr': 'Quitter la vue fractionnée avant/après',
        'ja': '前後分割表示を終了',
        'zh': '退出前后分割视图',
      }, 'Exit Before/After Split View');

  String get toggleBeforeAfterSplit => _t({
        'es': 'Alternar vista dividida antes/después',
        'de': 'Vorher/Nachher-Teilung umschalten',
        'fr': 'Activer/désactiver la vue fractionnée',
        'ja': '前後分割表示を切り替え',
        'zh': '切换前后分割视图',
      }, 'Toggle Before/After Split View');

  String get toggleSplitOrientation => _t({
        'es': 'Alternar orientación de vista dividida',
        'de': 'Teilungsausrichtung umschalten',
        'fr': 'Changer l\'orientation du fractionnement',
        'ja': '分割方向を切り替え',
        'zh': '切换分割方向',
      }, 'Toggle Split View Orientation');

  // History & Stacks Sheet Strings
  String get editHistoryAndBranches => _t({
        'es': 'Historial de edición y ramas',
        'de': 'Bearbeitungsverlauf & Zweige',
        'fr': 'Historique des modifications et branches',
        'ja': '編集履歴とブランチ',
        'zh': '编辑历史与分支',
      }, 'Edit History & Branches');

  String get editStacksSnapseed => _t({
        'es': 'Pilas de edición (paridad Snapseed)',
        'de': 'Bearbeitungsstapel (Snapseed-Parität)',
        'fr': 'Piles de retouches (parité Snapseed)',
        'ja': '編集スタック (Snapseed パリティ)',
        'zh': '编辑图层堆栈 (Snapseed 对齐)',
      }, 'Edit Stacks (Snapseed Parity)');

  String get snapshotsAndVirtualCopies => _t({
        'es': 'Instantáneas y copias virtuales',
        'de': 'Schnappschüsse & virtuelle Kopien',
        'fr': 'Instantanés et copies virtuelles',
        'ja': 'スナップショットと仮想コピー',
        'zh': '快照与虚拟副本',
      }, 'Snapshots & Virtual Copies');

  String get close => _t({
        'es': 'Cerrar',
        'de': 'Schließen',
        'fr': 'Fermer',
        'ja': '閉じる',
        'zh': '关闭',
      }, 'Close');


  String get cancel => _t({
        'es': 'Cancelar',
        'de': 'Abbrechen',
        'fr': 'Annuler',
        'ja': 'キャンセル',
        'zh': '取消',
      }, 'Cancel');

  String get apply => _t({
        'es': 'Aplicar',
        'de': 'Anwenden',
        'fr': 'Appliquer',
        'ja': '適用',
        'zh': '应用',
      }, 'Apply');

  String get save => _t({
        'es': 'Guardar',
        'de': 'Speichern',
        'fr': 'Enregistrer',
        'ja': '保存',
        'zh': '保存',
      }, 'Save');

  String get delete => _t({
        'es': 'Eliminar',
        'de': 'Löschen',
        'fr': 'Supprimer',
        'ja': '削除',
        'zh': '删除',
      }, 'Delete');

  String get reset => _t({
        'es': 'Restablecer',
        'de': 'Zurücksetzen',
        'fr': 'Réinitialiser',
        'ja': 'リセット',
        'zh': '重置',
      }, 'Reset');

  String get clear => _t({
        'es': 'Limpiar',
        'de': 'Löschen',
        'fr': 'Effacer',
        'ja': 'クリア',
        'zh': '清除',
      }, 'Clear');

  String get done => _t({
        'es': 'Hecho',
        'de': 'Fertig',
        'fr': 'Terminé',
        'ja': '完了',
        'zh': '完成',
      }, 'Done');

  String get open => _t({
        'es': 'Abrir',
        'de': 'Öffnen',
        'fr': 'Ouvrir',
        'ja': '開く',
        'zh': '打开',
      }, 'Open');

  String get share => _t({
        'es': 'Compartir',
        'de': 'Teilen',
        'fr': 'Partager',
        'ja': '共有',
        'zh': '分享',
      }, 'Share');

  String get tryAgain2 => _t({
        'es': 'Reintentar',
        'de': 'Erneut versuchen',
        'fr': 'Réessayer',
        'ja': '再試行',
        'zh': '重试',
      }, 'Retry');

  String get select => _t({
        'es': 'Seleccionar',
        'de': 'Auswählen',
        'fr': 'Sélectionner',
        'ja': '選択',
        'zh': '选择',
      }, 'Select');

  String get none => _t({
        'es': 'Ninguno',
        'de': 'Keine',
        'fr': 'Aucun',
        'ja': 'なし',
        'zh': '无',
      }, 'None');

  String get rename => _t({
        'es': 'Renombrar',
        'de': 'Umbenennen',
        'fr': 'Renommer',
        'ja': '名前を変更',
        'zh': '重命名',
      }, 'Rename');

  String get add => _t({
        'es': 'Añadir',
        'de': 'Hinzufügen',
        'fr': 'Ajouter',
        'ja': '追加',
        'zh': '添加',
      }, 'Add');

  String get galleryNoPhotosLoaded => _t({
        'es': 'No hay fotos cargadas en la galería',
        'de': 'Keine Fotos in der Galerie geladen',
        'fr': 'Aucune photo chargée dans la galerie',
        'ja': 'ギャラリーに写真が読み込まれていません',
        'zh': '图库中未加载照片',
      }, 'No photos loaded in gallery');

  String get galleryScanningDuplicates => _t({
        'es': 'Buscando duplicados mediante hash perceptual…',
        'de': 'Duplikate werden per perceptuellem Hash gesucht…',
        'fr': 'Recherche de doublons par hachage perceptuel…',
        'ja': '知覚ハッシュで重複を検索中…',
        'zh': '正在通过感知哈希扫描重复项…',
      }, 'Scanning for duplicates using perceptual hashing…');

  String get gallerySelectDuplicates => _t({
        'es': 'Seleccionar duplicados',
        'de': 'Duplikate auswählen',
        'fr': 'Sélectionner les doublons',
        'ja': '重複を選択',
        'zh': '选择重复项',
      }, 'Select Duplicates');

  String get galleryScanningQuality => _t({
        'es': 'Analizando nitidez y ojos de las fotos…',
        'de': 'Schärfe und Augen der Fotos werden geprüft…',
        'fr': 'Analyse de la netteté et des yeux des photos…',
        'ja': '写真のピントと目を検査中…',
        'zh': '正在检查照片清晰度与眼睛状态…',
      }, 'Scanning photos for blur & eye quality…');

  String get galleryScanCompleteSharp => _t({
        'es': 'Análisis completo: ¡Todas las fotos están nítidas!',
        'de': 'Prüfung abgeschlossen: Alle Fotos sind scharf!',
        'fr': 'Analyse terminée : toutes les photos sont nettes !',
        'ja': '検査完了：すべての写真が鮮明です！',
        'zh': '扫描完成：所有照片都很清晰！',
      }, 'Scan complete: All scanned photos look sharp!');

  String get galleryTagInCatalog => _t({
        'es': 'Etiquetar en el catálogo',
        'de': 'Im Katalog markieren',
        'fr': 'Étiqueter dans le catalogue',
        'ja': 'カタログにタグ付け',
        'zh': '在目录中标记',
      }, 'Tag in Catalog');

  String get galleryAutoImportStopped => _t({
        'es': 'Monitor de importación automática detenido',
        'de': 'Überwachung des Auto-Imports gestoppt',
        'fr': 'Surveillance de l\'import automatique arrêtée',
        'ja': '自動インポートの監視を停止しました',
        'zh': '自动导入文件夹监视已停止',
      }, 'Auto-import folder watcher stopped');

  String get galleryStudioTetheredShooting => _t({
        'es': 'Disparo tethered en estudio',
        'de': 'Studio-Tethered-Aufnahme',
        'fr': 'Prise de vue tethered en studio',
        'ja': 'スタジオ tether 撮影',
        'zh': '影棚联机拍摄',
      }, 'Studio Tethered Shooting');

  String get galleryVideoColorStudio => _t({
        'es': 'Estudio de color para vídeo',
        'de': 'Video-Farbstudio',
        'fr': 'Studio couleur vidéo',
        'ja': 'ビデオカラースタジオ',
        'zh': '视频调色工作室',
      }, 'Video Color Studio');

  String get galleryPrintContactSheet => _t({
        'es': 'Impresión y hoja de contactos',
        'de': 'Druck & Kontaktbogen',
        'fr': 'Impression & planche-contact',
        'ja': '印刷とコンタクトシート',
        'zh': '打印与联系表',
      }, 'Print & Contact Sheet');

  String get gallerySmartCollections => _t({
        'es': 'Colecciones inteligentes',
        'de': 'Intelligente Sammlungen',
        'fr': 'Collections intelligentes',
        'ja': 'スマートコレクション',
        'zh': '智能收藏集',
      }, 'Smart Collections');

  String get galleryFindCleanDuplicates => _t({
        'es': 'Buscar y limpiar duplicados',
        'de': 'Duplikate finden und bereinigen',
        'fr': 'Trouver et nettoyer les doublons',
        'ja': '重複の検出と整理',
        'zh': '查找并清理重复项',
      }, 'Find & Clean Duplicates');

  String get galleryCullBlurryClosedEyes => _t({
        'es': 'Descartar desenfocadas / ojos cerrados',
        'de': 'Unscharfe / geschlossene Augen auswählen',
        'fr': 'Élaguer flou / yeux fermés',
        'ja': 'ぼけ・閉眼写真の整理',
        'zh': '挑选模糊／闭眼照片',
      }, 'Cull Blurry / Closed Eyes');

  String get galleryAutoImportWatcher => _t({
        'es': 'Monitor de carpeta de importación automática',
        'de': 'Ordnerüberwachung für Auto-Import',
        'fr': 'Surveillance de dossier d\'import automatique',
        'ja': '自動インポートフォルダ監視',
        'zh': '自动导入文件夹监视器',
      }, 'Auto-Import Folder Watcher');

  String get galleryImportPhotos => _t({
        'es': 'Importar fotos...',
        'de': 'Fotos importieren...',
        'fr': 'Importer des photos...',
        'ja': '写真をインポート...',
        'zh': '导入照片...',
      }, 'Import photos...');

  String get galleryBuildPreviews => _t({
        'es': 'Generar vistas previas',
        'de': 'Vorschauen erstellen',
        'fr': 'Générer les aperçus',
        'ja': 'プレビューを生成',
        'zh': '生成预览图',
      }, 'Build previews');

  String get galleryPeopleAndFaces => _t({
        'es': 'Personas y rostros...',
        'de': 'Personen & Gesichter...',
        'fr': 'Personnes et visages...',
        'ja': '人物と顔...',
        'zh': '人物与人脸...',
      }, 'People & Faces...');

  String get galleryPlacesAndGpx => _t({
        'es': 'Lugares y pistas GPX...',
        'de': 'Orte & GPX-Tracks...',
        'fr': 'Lieux et traces GPX...',
        'ja': '場所と GPX トラック...',
        'zh': '地点与 GPX 轨迹...',
      }, 'Places & GPX...');

  String get galleryCatalogUndo => _t({
        'es': 'Deshacer acción de catálogo',
        'de': 'Katalog-Aktion rückgängig',
        'fr': 'Annuler l\'action du catalogue',
        'ja': 'カタログ操作を元に戻す',
        'zh': '撤销目录操作',
      }, 'Undo catalogue action');

  String get galleryCatalogRedo => _t({
        'es': 'Rehacer acción de catálogo',
        'de': 'Katalog-Aktion wiederholen',
        'fr': 'Rétablir l\'action du catalogue',
        'ja': 'カタログ操作をやり直す',
        'zh': '重做目录操作',
      }, 'Redo catalogue action');

  String get settingsDenoiseModels => _t({
        'es': 'Modelos de reducción de ruido',
        'de': 'Rauschunterdrückungs-Modelle',
        'fr': 'Modèles de réduction du bruit',
        'ja': 'ノイズ除去モデル',
        'zh': '降噪模型管理器',
      }, 'Denoise Models...');

  String get galleryPhotos => _t({
        'es': 'Fotos',
        'de': 'Fotos',
        'fr': 'Photos',
        'ja': '写真',
        'zh': '照片',
      }, 'Photos');

  String get galleryEdits => _t({
        'es': 'Ediciones',
        'de': 'Bearbeitungen',
        'fr': 'Éditions',
        'ja': '編集',
        'zh': '编辑',
      }, 'Edits');

  String get galleryImport => _t({
        'es': 'Importar',
        'de': 'Importieren',
        'fr': 'Importer',
        'ja': 'インポート',
        'zh': '导入',
      }, 'Import');

  String get galleryPrint => _t({
        'es': 'Imprimir',
        'de': 'Drucken',
        'fr': 'Imprimer',
        'ja': '印刷',
        'zh': '打印',
      }, 'Print');

  String get galleryTether => _t({
        'es': 'Tether',
        'de': 'Tethering',
        'fr': 'Tether',
        'ja': 'テザー',
        'zh': '联机拍摄',
      }, 'Tether');

  String get galleryTryTheEditor => _t({
        'es': 'Probar el editor',
        'de': 'Editor ausprobieren',
        'fr': 'Essayer l\'éditeur',
        'ja': 'エディタを試す',
        'zh': '试用编辑器',
      }, 'Try the editor');

  String get galleryChooseAFolder => _t({
        'es': 'Elige una carpeta',
        'de': 'Ordner auswählen',
        'fr': 'Choisir un dossier',
        'ja': 'フォルダを選択',
        'zh': '选择文件夹',
      }, 'Choose a folder');

  String get galleryOpenASample => _t({
        'es': 'Abrir un ejemplo',
        'de': 'Beispiel öffnen',
        'fr': 'Ouvrir un exemple',
        'ja': 'サンプルを開く',
        'zh': '打开示例',
      }, 'Open a sample');

  String get galleryAllowAccess => _t({
        'es': 'Permitir acceso',
        'de': 'Zugriff erlauben',
        'fr': 'Autoriser l\'accès',
        'ja': 'アクセスを許可',
        'zh': '允许访问',
      }, 'Allow access');

  String get galleryOpenSettings => _t({
        'es': 'Abrir ajustes',
        'de': 'Einstellungen öffnen',
        'fr': 'Ouvrir les paramètres',
        'ja': '設定を開く',
        'zh': '打开设置',
      }, 'Open settings');

  String get galleryTour => _t({
        'es': 'Visita guiada',
        'de': 'Tour',
        'fr': 'Visite',
        'ja': 'ツアー',
        'zh': '导览',
      }, 'Tour');

  String get exportFormatHeif => _t({
        'es': 'HEIF (ISO-BMFF)',
        'de': 'HEIF (ISO-BMFF)',
        'fr': 'HEIF (ISO-BMFF)',
        'ja': 'HEIF (ISO-BMFF)',
        'zh': 'HEIF (ISO-BMFF)',
      }, 'HEIF (ISO-BMFF)');

  String get exportFormatTiff16 => _t({
        'es': 'TIFF de 16 bits',
        'de': 'TIFF 16-Bit',
        'fr': 'TIFF 16 bits',
        'ja': 'TIFF 16ビット',
        'zh': 'TIFF 16 位',
      }, 'TIFF 16-bit');

  String get exportFormatRawDng => _t({
        'es': 'RAW DNG',
        'de': 'RAW DNG',
        'fr': 'RAW DNG',
        'ja': 'RAW DNG',
        'zh': 'RAW DNG',
      }, 'RAW DNG');

  String get exportFormatWebp => _t({
        'es': 'WebP',
        'de': 'WebP',
        'fr': 'WebP',
        'ja': 'WebP',
        'zh': 'WebP',
      }, 'WebP');

  String get exportFormatJxl => _t({
        'es': 'JPEG XL',
        'de': 'JPEG XL',
        'fr': 'JPEG XL',
        'ja': 'JPEG XL',
        'zh': 'JPEG XL',
      }, 'JPEG XL');

  String get exportColorSpaceSrgbWeb => _t({
        'es': 'sRGB (Web)',
        'de': 'sRGB (Web)',
        'fr': 'sRGB (Web)',
        'ja': 'sRGB (Web)',
        'zh': 'sRGB (Web)',
      }, 'sRGB (Web)');

  String get exportColorSpaceDisplayP3 => _t({
        'es': 'Display-P3 (WCG)',
        'de': 'Display-P3 (WCG)',
        'fr': 'Display-P3 (WCG)',
        'ja': 'Display-P3 (WCG)',
        'zh': 'Display-P3 (WCG)',
      }, 'Display-P3 (WCG)');

  String get exportUltraHdr => _t({
        'es': 'Ultra HDR (ISO 21496-1)',
        'de': 'Ultra HDR (ISO 21496-1)',
        'fr': 'Ultra HDR (ISO 21496-1)',
        'ja': 'Ultra HDR (ISO 21496-1)',
        'zh': 'Ultra HDR (ISO 21496-1)',
      }, 'Ultra HDR (ISO 21496-1)');

  String get exportEmbeddedGainMapDesc => _t({
        'es': 'Mapa de ganancia integrado para pantallas OLED y monitores HDR',
        'de': 'Eingebettete Gain Map für OLED-Bildschirme und HDR-Displays',
        'fr': 'Gain map intégré pour écrans OLED et affichages HDR',
        'ja': 'OLED画面・HDRディスプレイ向け埋め込みゲインマップ',
        'zh': '为 OLED 屏幕和 HDR 显示器嵌入增益图',
      }, 'Embedded gain map for OLED screens & HDR displays');

  String get exportPreventUpscaling => _t({
        'es': 'Evitar el escalado si el original es más pequeño',
        'de': 'Vergrößerung verhindern, wenn das Original kleiner ist',
        'fr': 'Empêcher l\'agrandissement si l\'original est plus petit',
        'ja': '元画像が小さい場合は拡大しない',
        'zh': '原始尺寸较小时禁止放大',
      }, 'Prevent upscaling if original is smaller');

  String get exportFrameScreen => _t({
        'es': 'Pantalla',
        'de': 'Bildschirm',
        'fr': 'Écran',
        'ja': 'スクリーン',
        'zh': '屏幕',
      }, 'Screen');

  String get exportFrameMattePaper => _t({
        'es': 'Papel mate',
        'de': 'Mattes Papier',
        'fr': 'Papier mat',
        'ja': 'マットペーパー',
        'zh': '哑光纸',
      }, 'Matte Paper');

  String get exportFrameGlossyPaper => _t({
        'es': 'Papel brillante',
        'de': 'Glänzendes Papier',
        'fr': 'Papier brillant',
        'ja': 'グロスペーパー',
        'zh': '光面纸',
      }, 'Glossy Paper');

  String get exportC2paTitle => _t({
        'es': 'Credenciales de contenido C2PA',
        'de': 'C2PA Content Credentials',
        'fr': 'Identifiants de contenu C2PA',
        'ja': 'C2PA コンテンツクレデンシャル',
        'zh': 'C2PA 内容凭证',
      }, 'C2PA Content Credentials');

  String get exportC2paDesc => _t({
        'es': 'Incrusta la trazabilidad criptográfica a prueba de manipulaciones en APP11',
        'de': 'Manipulationssichere kryptografische Herkunft in APP11 einbetten',
        'fr': 'Intègre une provenance cryptographique infalsifiable dans APP11',
        'ja': '改ざん検知可能な暗号学的来歴を APP11 に埋め込みます',
        'zh': '在 APP11 中嵌入防篡改的加密来源信息',
      }, 'Embed tamper-evident cryptographic provenance in APP11');

  String get exportPhotographerSignature => _t({
        'es': 'Firma de texto del fotógrafo',
        'de': 'Textsignatur des Fotografen',
        'fr': 'Signature textuelle du photographe',
        'ja': '写真家テキスト署名',
        'zh': '摄影师文字签名',
      }, 'Photographer Text Signature');

  String get exportPhotographerSignatureDesc => _t({
        'es': 'Tipografía vectorial con sombra difusa antihalo',
        'de': 'Vektor-Typografie mit Anti-Halo-Schlagschatten',
        'fr': 'Typographie vectorielle avec ombre portée anti-halo',
        'ja': 'アンチハロのドロップシャドウ付きベクタータイポグラフィ',
        'zh': '带抗光晕投影的矢量排版',
      }, 'Vector typography with anti-halation drop shadow');

  String get exportPlacementGrid => _t({
        'es': 'Cuadrícula de placement:',
        'de': 'Platzierungsraster:',
        'fr': 'Grille de placement :',
        'ja': '配置グリッド:',
        'zh': '位置网格：',
      }, 'Placement Grid:');

  String get exportColorTheme => _t({
        'es': 'Tema de color:',
        'de': 'Farbschema:',
        'fr': 'Thème de couleur :',
        'ja': 'カラーテーマ:',
        'zh': '配色主题：',
      }, 'Color Theme:');

  String get exportAntiHalationShadow => _t({
        'es': 'Sombra difusa antihalo',
        'de': 'Anti-Halo-Schlagschatten',
        'fr': 'Ombre portée anti-halo',
        'ja': 'アンチハロー ドロップシャドウ',
        'zh': '抗光晕投影',
      }, 'Anti-halation Drop Shadow');

  String get exportAntiHalationShadowDesc => _t({
        'es': 'Garantiza que el texto siga visible sobre cualquier fondo',
        'de': 'Sorgt dafür, dass Text auf jedem Hintergrund lesbar bleibt',
        'fr': 'Garantit que le texte reste lisible sur tout fond',
        'ja': 'どんな写真背景でも文字が読めるようにします',
        'zh': '确保文字在任何照片背景上都清晰可见',
      }, 'Ensures text remains visible on any photo background');

  String get exportCustomGraphicLogo => _t({
        'es': 'Logotipo gráfico personalizado (PNG)',
        'de': 'Eigenes Grafiklogo (PNG)',
        'fr': 'Logo graphique personnalisé (PNG)',
        'ja': 'カスタムグラフィックロゴ (PNG)',
        'zh': '自定义图形标志 (PNG)',
      }, 'Custom Graphic Logo (PNG)');

  String get exportCustomGraphicLogoDesc => _t({
        'es': 'Marca de agua con logo vectorial/PNG transparente',
        'de': 'Wasserzeichen mit transparentem Vektor-/PNG-Logo',
        'fr': 'Filigrane avec logo vectoriel/PNG transparent',
        'ja': '透明なベクター／PNG ロゴの透かし',
        'zh': '透明矢量／PNG 标志水印',
      }, 'Transparent vector/PNG logo watermark');

  String get exportTiledPattern => _t({
        'es': 'Patrón en mosaico (protección de pruebas de cliente)',
        'de': 'Gekacheltes Muster (Kundenproof-Schutz)',
        'fr': 'Motif en mosaïque (protection des épreuves client)',
        'ja': 'タイル模様（クライアント校正保護）',
        'zh': '平铺图案（客户样张保护）',
      }, 'Tiled Pattern (Client Proof Protection)');

  String get exportTiledPatternDesc => _t({
        'es': 'Repite la marca de agua en todo el lienzo para pruebas',
        'de': 'Wiederholt das Wasserzeichen über die gesamte Fläche',
        'fr': 'Répète le filigrane sur toute la toile pour les épreuves',
        'ja': '校正用にキャンバス全面で透かしを並べます',
        'zh': '在整个画布上重复水印以用于样张',
      }, 'Repeats watermark across full canvas for proofing');

  String get exportMuseumFrame => _t({
        'es': 'Marco de museo (pasatex EXIF)',
        'de': 'Museumsrahmen (EXIF-Passepartout)',
        'fr': 'Cadre de musée (passe-partout EXIF)',
        'ja': 'ミュージアムフレーム (EXIF マット)',
        'zh': '博物馆装裱框 (EXIF 卡纸)',
      }, 'Museum Frame (EXIF Mat)');

  String get exportMuseumFrameDesc => _t({
        'es': 'Amplía el lienzo con borde de galería y tipografía de cámara',
        'de': 'Erweitert die Fläche mit Galerie-Rand und Kameratypografie',
        'fr': 'Étend la toile avec bordure de galerie et typographie d\'appareil',
        'ja': 'ギャラリーの枠とカメラタイポグラフィでキャンバスを拡張します',
        'zh': '以画廊边框和相机字体扩展画布',
      }, 'Expands canvas with gallery border & camera typography');

  String get exportThemeStudioWhite => _t({
        'es': 'Blanco de estudio',
        'de': 'Studioweiß',
        'fr': 'Blanc studio',
        'ja': 'スタジオホワイト',
        'zh': '影棚白',
      }, 'Studio White');

  String get exportThemeMatteDark => _t({
        'es': 'Negro mate',
        'de': 'Mattes Schwarz',
        'fr': 'Noir mat',
        'ja': 'マットダーク',
        'zh': '哑光深色',
      }, 'Matte Dark');

  String get exportThemeWarmGallery => _t({
        'es': 'Galería cálida',
        'de': 'Warme Galerie',
        'fr': 'Galerie chaleureuse',
        'ja': 'ウォームギャラリー',
        'zh': '暖调画廊',
      }, 'Warm Gallery');

  String get exportOfflineBadge => _t({
        'es': 'Insignia sin conexión de ApertureX',
        'de': 'ApertureX-Offline-Badge',
        'fr': 'Badge hors ligne ApertureX',
        'ja': 'ApertureX オフラインバッジ',
        'zh': 'ApertureX 离线徽章',
      }, 'ApertureX Offline Badge');

  String get exportOfflineBadgeText => _t({
        'es': '⬡ Editado en ApertureX | 100 % sin conexión',
        'de': '⬡ In ApertureX bearbeitet | 100 % offline',
        'fr': '⬡ Édité dans ApertureX | 100 % hors ligne',
        'ja': '⬡ ApertureX で編集 | 100% オフライン',
        'zh': '⬡ 在 ApertureX 中编辑 | 100% 离线',
      }, '⬡ Edited in ApertureX | 100% Offline');

  String get exportOpenProStudio => _t({
        'es': 'Abrir el estudio de exportación Pro',
        'de': 'Pro-Export-Studio öffnen',
        'fr': 'Ouvrir le studio d\'export Pro',
        'ja': 'Pro エクスポートスタジオを開く',
        'zh': '打开专业导出工作室',
      }, 'Open Pro Export Studio');

  String get exportSaveToApertureX => _t({
        'es': 'Guardar en ApertureX',
        'de': 'In ApertureX speichern',
        'fr': 'Enregistrer dans ApertureX',
        'ja': 'ApertureX に保存',
        'zh': '保存到 ApertureX',
      }, 'Save to ApertureX');

  String get exportSaveToPhotos => _t({
        'es': 'Guardar en Fotos',
        'de': 'In Fotos speichern',
        'fr': 'Enregistrer dans Photos',
        'ja': '写真に保存',
        'zh': '保存到照片',
      }, 'Save to Photos');

  String get exportTiff16Option => _t({
        'es': 'Exportar TIFF de 16 bits',
        'de': 'TIFF 16-Bit exportieren',
        'fr': 'Exporter en TIFF 16 bits',
        'ja': 'TIFF 16ビットで書き出し',
        'zh': '导出 TIFF 16 位',
      }, 'Export TIFF 16-bit');

  String get exportBackgroundQueue => _t({
        'es': 'Exportación en cola de fondo',
        'de': 'Export in der Hintergrundwarteschlange',
        'fr': 'Export en file d\'arrière-plan',
        'ja': 'バックグラウンドキュー書き出し',
        'zh': '后台队列导出',
      }, 'Background Queue Export');

  String get exportShareEllipsis => _t({
        'es': 'Compartir…',
        'de': 'Teilen…',
        'fr': 'Partager…',
        'ja': '共有…',
        'zh': '分享…',
      }, 'Share…');

  String get exportSaveCopy => _t({
        'es': 'Guardar copia',
        'de': 'Kopie speichern',
        'fr': 'Enregistrer une copie',
        'ja': 'コピーを保存',
        'zh': '保存副本',
      }, 'Save Copy');

  String get exportOverwrite => _t({
        'es': 'Sobrescribir',
        'de': 'Überschreiben',
        'fr': 'Écraser',
        'ja': '上書き',
        'zh': '覆盖',
      }, 'Overwrite');

  String get exportBottomRight => _t({
        'es': 'Abajo a la derecha',
        'de': 'Unten rechts',
        'fr': 'En bas à droite',
        'ja': '右下',
        'zh': '右下',
      }, 'Bottom Right');

  String get exportBottomLeft => _t({
        'es': 'Abajo a la izquierda',
        'de': 'Unten links',
        'fr': 'En bas à gauche',
        'ja': '左下',
        'zh': '左下',
      }, 'Bottom Left');

  String get exportTopRight => _t({
        'es': 'Arriba a la derecha',
        'de': 'Oben rechts',
        'fr': 'En haut à droite',
        'ja': '右上',
        'zh': '右上',
      }, 'Top Right');

  String get settingsPrecisionPanels => _t({
        'es': 'Paneles de precisión',
        'de': 'Präzisionspanele',
        'fr': 'Panneaux de précision',
        'ja': '精密パネル',
        'zh': '精密面板',
      }, 'Precision Panels');

  String get settingsSnapseedGestures => _t({
        'es': 'Gestos Snapseed',
        'de': 'Snapseed-Gesten',
        'fr': 'Gestes Snapseed',
        'ja': 'Snapseed ジェスチャー',
        'zh': 'Snapseed 手势',
      }, 'Snapseed Gestures');

  String get settingsInvertedStylusEraser => _t({
        'es': 'Borrador con lápiz invertido',
        'de': 'Umgekehrter Stift als Radiergummi',
        'fr': 'Gomme inversée avec le stylet',
        'ja': '反転stylus消去',
        'zh': '反用手写笔橡皮擦',
      }, 'Inverted Stylus Eraser');

  String get settingsInvertedStylusEraserDesc => _t({
        'es': 'Invierte el lápiz activo al modo borrador para eliminar máscaras',
        'de': 'Aktiven Stift in Radiermodus schalten, um Masken zu entfernen',
        'fr': 'Basculer le stylet actif en mode gomme pour retirer les masques',
        'ja': 'ペンを消去モードに切り替えてマスクを削除します',
        'zh': '将活动手写笔切换为橡皮擦模式以移除蒙版',
      }, 'Flip active pen to eraser mode for mask removal');

  String get settingsOriginal => _t({
        'es': 'Original',
        'de': 'Original',
        'fr': 'Original',
        'ja': 'オリジナル',
        'zh': '原始',
      }, 'Original');

  String get settingsAiModelsPlugins => _t({
        'es': 'Modelos y plugins de IA (Neural Forge)',
        'de': 'KI-Modelle und Plugins (Neural Forge)',
        'fr': 'Modèles et plugins IA (Neural Forge)',
        'ja': 'AI モデルとプラグイン (Neural Forge)',
        'zh': 'AI 模型与插件 (Neural Forge)',
      }, 'AI Models & Plugins (Neural Forge)');

  String get settingsAiModelsPluginsDesc => _t({
        'es': 'Instala modelos de IA personalizados mediante enlaces de GitHub, HuggingFace o archivos',
        'de': 'Installiere eigene KI-Modelle über GitHub-Links, HuggingFace oder Dateien',
        'fr': 'Installez des modèles IA personnalisés via liens GitHub, HuggingFace ou fichiers',
        'ja': 'GitHub リンク、HuggingFace、ファイルからカスタム AI モデルをインストール',
        'zh': '通过 GitHub 链接、HuggingFace 或文件安装自定义 AI 模型',
      }, 'Install custom AI models via GitHub links, HuggingFace, or files');

  String get settingsDiagnosticsDesc => _t({
        'es': 'Registro de diagnóstico en el dispositivo de eventos del editor y del motor',
        'de': 'Geräteinternes Diagnoseprotokoll für Editor- und Engine-Ereignisse',
        'fr': 'Flux de diagnostic local des événements de l\'éditeur et du moteur',
        'ja': 'エディターとエンジンのイベントを端末内で診断ログに記録',
        'zh': '在设备上记录编辑器与引擎事件的诊断日志',
      }, 'On-device diagnostic feed of editor and engine events');

  String get settingsAcademy => _t({
        'es': 'ApertureX Academy',
        'de': 'ApertureX Academy',
        'fr': 'ApertureX Academy',
        'ja': 'ApertureX Academy',
        'zh': 'ApertureX Academy',
      }, 'ApertureX Academy');

  String get settingsAcademyDesc => _t({
        'es': 'Guías interactivas de herramientas, consejos pro y clases de fotografía',
        'de': 'Interaktive Werkzeugführer, Profi-Tipps und Fotografie-Masterclasses',
        'fr': 'Guides interactifs, conseils pro et masterclasses de photographie',
        'ja': 'インタラクティブなツールガイド、プロのヒント、フォトマスタークラス',
        'zh': '交互式工具指南、专业技巧与摄影大师课',
      }, 'Interactive tool guides, pro tips, and photography masterclasses');

  String get settingsOnboardingTour => _t({
        'es': 'Visita guiada de incorporación',
        'de': 'App-Onboarding-Tour',
        'fr': 'Visite de découverte de l\'application',
        'ja': 'アプリのオンボーディングツアー',
        'zh': '应用入门导览',
      }, 'App Onboarding Tour');

  String get settingsOnboardingTourDesc => _t({
        'es': 'Reinicia la visita guiada interactiva y la configuración del estudio',
        'de': 'Startet die interaktive Einführung und die Studio-Einrichtung neu',
        'fr': 'Relance la visite interactive initiale et la configuration du studio',
        'ja': 'インタラクティブな初回ツアーとスタジオ設定をやり直します',
        'zh': '重新启动交互式首次导览和工作室设置',
      }, 'Relaunch the interactive first-run tour and studio setup');

  String get settingsGesturesShortcuts => _t({
        'es': 'Gestos y atajos del editor',
        'de': 'Editor-Gesten und Tastenkürzel',
        'fr': 'Gestes et raccourcis de l\'éditeur',
        'ja': 'エディターのジェスチャーとショートカット',
        'zh': '编辑器手势与快捷键',
      }, 'Editor Gestures & Shortcuts');

  String get settingsGesturesShortcutsDesc => _t({
        'es': 'Gestos táctiles interactivos, flujo con lápiz y atajos de teclado',
        'de': 'Interaktive Touch-Gesten, Stift-Workflow und Tastenkürzel',
        'fr': 'Gestes tactiles interactifs, flux au stylet et raccourcis clavier',
        'ja': 'インタラクティブなタッチジェスチャー、stylusワークフロー、キーボードショートカット',
        'zh': '交互式触摸手势、手写笔工作流与键盘快捷键',
      }, 'Interactive touch gestures, stylus workflow, and keyboard shortcuts');

  String get settingsCheckForUpdates => _t({
        'es': 'Buscar actualizaciones',
        'de': 'Nach Updates suchen',
        'fr': 'Rechercher des mises à jour',
        'ja': '更新を確認',
        'zh': '检查更新',
      }, 'Check for Updates');

  String get settingsCheckForUpdatesDesc => _t({
        'es': 'Consulta las versiones de GitHub para ver la última versión y el registro de cambios',
        'de': 'GitHub-Releases auf die neueste Version und das Änderungsprotokoll prüfen',
        'fr': 'Consulter les versions GitHub pour la dernière version et le journal des modifications',
        'ja': 'GitHub リリースで最新バージョンと変更履歴を確認します',
        'zh': '在 GitHub Releases 中查看最新版本与更新日志',
      }, 'Check GitHub Releases for the latest version & changelog');

  String get settingsAboutDevelopers => _t({
        'es': 'Acerca de ApertureX y sus desarrolladores',
        'de': 'Über ApertureX und die Entwickler',
        'fr': 'À propos d\'ApertureX et des développeurs',
        'ja': 'ApertureX と開発者について',
        'zh': '关于 ApertureX 与开发者',
      }, 'About ApertureX & Developers');

  String get settingsOpenSourceLicenses => _t({
        'es': 'Licencias de código abierto',
        'de': 'Open-Source-Lizenzen',
        'fr': 'Licences open source',
        'ja': 'オープンソースライセンス',
        'zh': '开源许可证',
      }, 'Open-Source Licenses');

  String get settingsOpenSourceLicensesDesc => _t({
        'es': 'GPL-3.0, MIT, Apache-2.0, BSD-3 y dependencias del motor',
        'de': 'GPL-3.0, MIT, Apache-2.0, BSD-3 und Engine-Abhängigkeiten',
        'fr': 'GPL-3.0, MIT, Apache-2.0, BSD-3 et dépendances du moteur',
        'ja': 'GPL-3.0、MIT、Apache-2.0、BSD-3 とエンジンの依存関係',
        'zh': 'GPL-3.0、MIT、Apache-2.0、BSD-3 及引擎依赖项',
      }, 'GPL-3.0, MIT, Apache-2.0, BSD-3, and engine dependencies');

  String get settingsLgplNotice => _t({
        'es': 'Aviso de cumplimiento de LGPL (#67)',
        'de': 'LGPL-Konformitätshinweis (#67)',
        'fr': 'Avis de conformité LGPL (#67)',
        'ja': 'LGPL 準拠に関する告知 (#67)',
        'zh': 'LGPL 合规声明 (#67)',
      }, 'LGPL Compliance Notice (#67)');

  String get settingsLgplNoticeDesc => _t({
        'es': 'Enlaza dinámicamente LibRaw y Lensfun bajo LGPL v2.1/v3.',
        'de': 'Bindet LibRaw und Lensfun dynamisch unter LGPL v2.1/v3 ein.',
        'fr': 'Lie dynamiquement LibRaw et Lensfun sous LGPL v2.1/v3.',
        'ja': 'LGPL v2.1/v3 の下で LibRaw と Lensfun を動的にリンクしています。',
        'zh': '依据 LGPL v2.1/v3 动态链接 LibRaw 与 Lensfun。',
      }, 'Dynamically links LibRaw and Lensfun under LGPL v2.1/v3.');

  String get printStudioTitle => _t({
        'es': 'Estudio de impresión y hoja de contactos',
        'de': 'Druck- und Kontaktbogen-Studio',
        'fr': 'Studio impression et planche-contact',
        'ja': '印刷・コンタクトシートスタジオ',
        'zh': '打印与联系表工作室',
      }, 'Print & Contact Sheet Studio');

  String get printExportPdf => _t({
        'es': 'Exportar PDF',
        'de': 'PDF exportieren',
        'fr': 'Exporter en PDF',
        'ja': 'PDF を書き出す',
        'zh': '导出 PDF',
      }, 'Export PDF');

  String get printPaperSize => _t({
        'es': 'Tamaño del papel',
        'de': 'Papierformat',
        'fr': 'Format du papier',
        'ja': '用紙サイズ',
        'zh': '纸张尺寸',
      }, 'Paper Size');

  String get printOrientation => _t({
        'es': 'Orientación',
        'de': 'Ausrichtung',
        'fr': 'Orientation',
        'ja': '方向',
        'zh': '方向',
      }, 'Orientation');

  String get printPortrait => _t({
        'es': 'Vertical',
        'de': 'Hochformat',
        'fr': 'Portrait',
        'ja': '縦',
        'zh': '纵向',
      }, 'Portrait');

  String get printLandscape => _t({
        'es': 'Horizontal',
        'de': 'Querformat',
        'fr': 'Paysage',
        'ja': '横',
        'zh': '横向',
      }, 'Landscape');

  String get printCutMarks => _t({
        'es': 'Marcas de corte',
        'de': 'Schnittmarken',
        'fr': 'Traits de coupe',
        'ja': 'トリムマーク',
        'zh': '裁切标记',
      }, 'Cut Marks');

  String get printCutMarksDesc => _t({
        'es': 'Dibuja guías de recorte en las esquinas',
        'de': 'Zeigt Schnitt- und Beschnittlinien in den Ecken an',
        'fr': 'Affiche les repères de coupe et de rognage dans les coins',
        'ja': '角にトリム／クロップのガイド線を描画します',
        'zh': '在角部绘制裁切／裁边参考线',
      }, 'Render corner crop/trim guidelines');

  String get printPageNumbers => _t({
        'es': 'Números de página',
        'de': 'Seitenzahlen',
        'fr': 'Numéros de page',
        'ja': 'ページ番号',
        'zh': '页码',
      }, 'Page Numbers');

  String get printPageNumbersDesc => _t({
        'es': 'Numeración de páginas al pie de la página',
        'de': 'Seitennummerierung am Seitenfuß',
        'fr': 'Pagination en bas de page',
        'ja': 'ページ下部にページ番号を印刷します',
        'zh': '在页面底部打印页码',
      }, 'Print pagination at bottom of page');

  String get printLayoutMode => _t({
        'es': 'Modo de diseño',
        'de': 'Layout-Modus',
        'fr': 'Mode de mise en page',
        'ja': 'レイアウトモード',
        'zh': '布局模式',
      }, 'Layout Mode');

  String get printSinglePhoto => _t({
        'es': 'Foto única',
        'de': 'Einzelfoto',
        'fr': 'Photo unique',
        'ja': '単一写真',
        'zh': '单张照片',
      }, 'Single Photo');

  String get printLayoutContactSheet => _t({
        'es': 'Hoja de contactos',
        'de': 'Kontaktabzug',
        'fr': 'Planche contact',
        'ja': 'コンタクトシート',
        'zh': '缩略图索引',
      }, 'Contact Sheet');

  String get printGridDimensions => _t({
        'es': 'Dimensiones de la cuadrícula',
        'de': 'Rastermaße',
        'fr': 'Dimensions de la grille',
        'ja': 'グリッド寸法',
        'zh': '网格尺寸',
      }, 'Grid Dimensions');

  String get printCellBorders => _t({
        'es': 'Bordes de celda',
        'de': 'Zellränder',
        'fr': 'Bordures des cases',
        'ja': 'セル罫線',
        'zh': '单元格边框',
      }, 'Cell Borders');

  String get printMargins => _t({
        'es': 'Márgenes (mm)',
        'de': 'Ränder (mm)',
        'fr': 'Marges (mm)',
        'ja': '余白 (mm)',
        'zh': '边距 (mm)',
      }, 'Margins (mm)');

  String get printEnableSoftProofing => _t({
        'es': 'Activar la prueba en papel',
        'de': 'Soft Proofing aktivieren',
        'fr': 'Activer l\'épreuve papier',
        'ja': 'ソフトプルーフを有効化',
        'zh': '启用软打样',
      }, 'Enable Soft Proofing');

  String get printEnableSoftProofingDesc => _t({
        'es': 'Simula la salida de la impresora y el papel de destino',
        'de': 'Simuliert die Ausgabe von Zieldrucker und Papier',
        'fr': 'Simule le rendu de l\'imprimante et du papier cibles',
        'ja': '対象プリンターと用紙の出力結果をシミュレートします',
        'zh': '模拟目标打印机与纸张的输出效果',
      }, 'Simulate target printer & paper output');

  String get printTargetProfile => _t({
        'es': 'Perfil de destino / ICC',
        'de': 'Zielprofil / ICC',
        'fr': 'Profil cible / ICC',
        'ja': '対象プロファイル / ICC',
        'zh': '目标配置文件 / ICC',
      }, 'Target Profile / ICC');

  String get printRenderingIntent => _t({
        'es': 'Intención de renderizado',
        'de': 'Rendering Intent',
        'fr': 'Intention de rendu',
        'ja': 'レンダリング意図',
        'zh': '渲染意图',
      }, 'Rendering Intent');

  String get printSimulatePaperInk => _t({
        'es': 'Simular papel y tinta',
        'de': 'Papier und Tinte simulieren',
        'fr': 'Simuler le papier et l\'encre',
        'ja': '用紙とインクをシミュレート',
        'zh': '模拟纸张与油墨',
      }, 'Simulate Paper & Ink');

  String get printSimulatePaperInkDesc => _t({
        'es': 'Simula el punto blanco del papel y el límite de negro DMax de la tinta',
        'de': 'Simuliert Weißpunkt des Papiers und DMax-Schwarzgrenze der Tinte',
        'fr': 'Simule le point blanc du papier et la limite de noir DMax de l\'encre',
        'ja': '用紙の白点とインクの DMax 黒域をシミュレートします',
        'zh': '模拟纸张白点与油墨 DMax 黑位极限',
      }, 'Simulate paper white point & ink DMax black limit');

  String get printGamutWarning => _t({
        'es': 'Aviso de gamut',
        'de': 'Gamut-Warnung',
        'fr': 'Alerte de gamut',
        'ja': '色域警告',
        'zh': '色域警告',
      }, 'Gamut Warning');

  String get printGamutWarningDesc => _t({
        'es': 'Colores destacados que superan el gamut de la impresora de destino',
        'de': 'Lichterfarben, die das Gamut des Zieldruckers überschreiten',
        'fr': 'Couleurs hautes en lumière dépassant le gamut de l\'imprimante cible',
        'ja': '対象プリンターの gamut を超える明るい色',
        'zh': '超出目标打印机色域的高光颜色',
      }, 'Highlight colors exceeding target printer gamut');

  String get printShowCaptions => _t({
        'es': 'Mostrar rótulos',
        'de': 'Bildbeschriftungen anzeigen',
        'fr': 'Afficher les légendes',
        'ja': 'キャプションを表示',
        'zh': '显示说明文字',
      }, 'Show Captions');

  String get printShowCaptionsDesc => _t({
        'es': 'Incluye anotaciones de metadatos bajo las fotos',
        'de': 'Metadaten-Anmerkungen unter den Fotos einfügen',
        'fr': 'Inclure les annotations de métadonnées sous les photos',
        'ja': '写真の下にメタデータ注釈を配置します',
        'zh': '在照片下方包含元数据标注',
      }, 'Include metadata annotations under photos');

  String get printFilename => _t({
        'es': 'Nombre de archivo',
        'de': 'Dateiname',
        'fr': 'Nom du fichier',
        'ja': 'ファイル名',
        'zh': '文件名',
      }, 'Filename');

  String get printExifExposure => _t({
        'es': 'Exposición EXIF',
        'de': 'EXIF-Belichtung',
        'fr': 'Exposition EXIF',
        'ja': 'EXIF 露出',
        'zh': 'EXIF 曝光',
      }, 'EXIF Exposure');

  String get printExifExposureDesc => _t({
        'es': 'Velocidad de obturación, apertura y ajuste ISO',
        'de': 'Verschlusszeit, Blende und ISO-Einstellung',
        'fr': 'Vitesse d\'obturation, ouverture et réglage ISO',
        'ja': 'シャッター速度、絞り、ISO 設定',
        'zh': '快门速度、光圈与 ISO 设置',
      }, 'Shutter, aperture, and ISO settings');

  String get settingsTileLimitDefault => _t({
        'es': '512 MB (predeterminado)',
        'de': '512 MB (Standard)',
        'fr': '512 Mo (par défaut)',
        'ja': '512 MB（デフォルト）',
        'zh': '512 MB（默认）',
      }, '512 MB (Default)');

  String get galleryWelcomeTitle => _t({
        'es': 'Te damos la bienvenida a ApertureX',
        'de': 'Willkommen bei ApertureX',
        'fr': 'Bienvenue dans ApertureX',
        'ja': 'ApertureX へようこそ',
        'zh': '欢迎使用 ApertureX',
      }, 'Welcome to ApertureX');

  String get galleryWelcomeSubtitle => _t({
        'es': 'Haz un recorrido rápido por las interfaces duales y las herramientas pro',
        'de': 'Kurzer Rundgang durch die dualen Shells und die Profi-Werkzeuge',
        'fr': 'Visite rapide des doubles interfaces et des outils pro',
        'ja': 'デュアルシェルとプロツールを素早く紹介',
        'zh': '快速了解双重界面与专业工具',
      }, 'Take a quick tour of dual shells & pro tools');

  String get exportStudioTitle => _t({
        'es': 'Estudio de exportación',
        'de': 'Export-Studio',
        'fr': 'Studio d\'export',
        'ja': 'エクスポートスタジオ',
        'zh': '导出工作室',
      }, 'Export Studio');

  String get exportUpdatingWatermark => _t({
        'es': 'Actualizando la marca de agua…',
        'de': 'Wasserzeichen wird aktualisiert…',
        'fr': 'Mise à jour du filigrane…',
        'ja': '透かしを更新中…',
        'zh': '正在更新水印…',
      }, 'Updating watermark…');

  String get exportQuickProfiles => _t({
        'es': 'PERFILES RÁPIDOS',
        'de': 'SCHNELLPROFILE',
        'fr': 'PROFILS RAPIDES',
        'ja': 'クイックプロファイル',
        'zh': '快速配置文件',
      }, 'QUICK PROFILES');

  String get exportHeifContainerDesc => _t({
        'es': 'Contenedor ISO-BMFF estándar (marca mif1 con elemento de imagen JPEG). Totalmente compatible con lectores HEIF estándar sin códecs propietarios.',
        'de': 'Standard-ISO-BMFF-Container (mif1-Marke mit JPEG-Bildelement). Vollständig kompatibel mit Standard-HEIF-Readern ohne proprietäre Codecs.',
        'fr': 'Conteneur ISO-BMFF standard (marque mif1 avec élément image JPEG). Entièrement compatible avec les lecteurs HEIF standard, sans codecs propriétaires.',
        'ja': '標準 ISO-BMFF コンテナー（mif1 ブランド、JPEG 画像アイテム）。独自 codecs なしで標準 HEIF リーダーと完全に互換。',
        'zh': '标准 ISO-BMFF 容器（mif1 标识，JPEG 图像项）。无需专有编解码器即可与标准 HEIF 阅读器完全兼容。',
      }, 'Standard ISO-BMFF container (mif1 brand with JPEG image item). Fully compatible with standard HEIF readers without proprietary codecs.');

  String get exportColorSpaceLabel => _t({
        'es': 'Espacio de color:',
        'de': 'Farbraum:',
        'fr': 'Espace colorimétrique :',
        'ja': 'カラースペース:',
        'zh': '色彩空间：',
      }, 'Color Space:');

  String get exportWatermarkStyles => _t({
        'es': 'Estilos de marca de agua:',
        'de': 'Wasserzeichen-Stile:',
        'fr': 'Styles de filigrane :',
        'ja': '透かしスタイル:',
        'zh': '水印样式：',
      }, 'Watermark Styles:');

  String get exportSaveTitle => _t({
        'es': 'Exportar y guardar',
        'de': 'Exportieren und speichern',
        'fr': 'Exporter et enregistrer',
        'ja': '書き出しと保存',
        'zh': '导出与保存',
      }, 'Export & Save');

  String get exportProStudioDesc => _t({
        'es': 'Lienzo de exportación de página completa al estilo Lightroom y suite de marcas de agua',
        'de': 'Exportfläche im Lightroom-Stil über die ganze Seite samt Wasserzeichen-Paket',
        'fr': 'Zone d\'export pleine page façon Lightroom et suite de filigranes',
        'ja': 'Lightroom 風フルページ書き出しキャンバスと透かしスイート',
        'zh': '全页 Lightroom 风格导出画布与水印套件',
      }, 'Full-page Lightroom-style export canvas & watermarking suite');

  String get exportSaveToApertureXDesc => _t({
        'es': 'Renderiza e indexa en la galería de Ediciones de la app',
        'de': 'In der Bearbeitungsgalerie der App rendern und indexieren',
        'fr': 'Rendu et indexation dans la galerie Éditions de l\'application',
        'ja': 'アプリ内「編集」ギャラリーにレンダリングして登録',
        'zh': '在应用内“编辑”图库中渲染并建立索引',
      }, 'Render and index in the in-app Edits gallery');

  String get exportSaveToPhotosDesc => _t({
        'es': 'JPEG a resolución completa con XMP sidecar en el dispositivo',
        'de': 'JPEG in voller Auflösung mit XMP-Sidecar auf dem Gerät',
        'fr': 'JPEG pleine résolution avec sidecar XMP sur l\'appareil',
        'ja': 'フル解像度 JPEG と XMP サイドカーをデバイスへ',
        'zh': '全分辨率 JPEG 与 XMP 边车文件写入设备',
      }, 'Full-resolution JPEG with XMP sidecar to device');

  String get exportPngOption => _t({
        'es': 'Exportar PNG (sin pérdida de 8 bits)',
        'de': 'PNG exportieren (verlustfrei, 8 Bit)',
        'fr': 'Exporter en PNG (sans perte, 8 bits)',
        'ja': 'PNG を書き出し（无损 8 ビット）',
        'zh': '导出 PNG（无损 8 位）',
      }, 'Export PNG (Lossless 8-bit)');

  String get exportPngOptionDesc => _t({
        'es': 'PNG comprimido sin pérdida para imprenta, web y archivo',
        'de': 'Verlustfrei komprimiertes PNG für Druck, Web und Archiv',
        'fr': 'PNG compressé sans perte pour impression, web et archivage',
        'ja': '印刷・Web・アーカイブ向けの無損失圧縮 PNG',
        'zh': '用于印刷、网页与归档的无损压缩 PNG',
      }, 'Lossless compressed PNG for print, web & archival');

  String get exportWebpOption => _t({
        'es': 'Exportar WebP',
        'de': 'WebP exportieren',
        'fr': 'Exporter en WebP',
        'ja': 'WebP を書き出し',
        'zh': '导出 WebP',
      }, 'Export WebP');

  String get exportWebpOptionDesc => _t({
        'es': 'WebP con o sin pérdida para web y uso en redes sociales',
        'de': 'WebP mit oder ohne Kompression für Web und soziale Medien',
        'fr': 'WebP avec ou sans perte pour le web et les réseaux sociaux',
        'ja': 'Web およびソーシャルメディア向けの可逆／非可逆 WebP',
        'zh': '用于网页与社交媒体的有损/无损 WebP',
      }, 'Lossless or lossy WebP for web & social media');

  String get exportJxlOption => _t({
        'es': 'Exportar JPEG XL',
        'de': 'JPEG XL exportieren',
        'fr': 'Exporter en JPEG XL',
        'ja': 'JPEG XL を書き出し',
        'zh': '导出 JPEG XL',
      }, 'Export JPEG XL');

  String get exportJxlOptionDesc => _t({
        'es': 'JPEG XL con alta eficiencia para web y archivo',
        'de': 'Hocheffizientes JPEG XL für Web und Archiv',
        'fr': 'JPEG XL à haute efficience pour le web et l’archivage',
        'ja': 'Web およびアーカイブ向けの高効率 JPEG XL',
        'zh': '用于网页与归档的高效率 JPEG XL',
      }, 'High-efficiency JPEG XL for web & archival');

  String get exportDngOption => _t({
        'es': 'Exportar DNG (sin pérdida + ediciones)',
        'de': 'DNG exportieren (verlustfrei + Bearbeitungen)',
        'fr': 'Exporter en DNG (sans perte + éditions)',
        'ja': 'DNG を書き出し（無損失＋編集）',
        'zh': '导出 DNG（无损＋编辑）',
      }, 'Export DNG (Lossless + Edits)');

  String get exportDngOptionDesc => _t({
        'es': 'Datos CFA originales del sensor con receta XMP inyectada',
        'de': 'Originale CFA-Sensordaten mit eingebettetem XMP-Rezept',
        'fr': 'Données CFA brutes du capteur avec recette XMP injectée',
        'ja': '元の CFA センサーデータに XMP レシピを埋め込み',
        'zh': '原始 CFA 传感器数据并注入 XMP 配方',
      }, 'Original raw CFA sensor data with injected XMP recipe');

  String get exportBackgroundQueueDesc => _t({
        'es': 'Encola la exportación en segundo plano para que sigas editando',
        'de': 'Export im Hintergrund einreihen, damit du weiter bearbeiten kannst',
        'fr': 'Met l\'export en file d\'arrière-plan pour continuer à éditer',
        'ja': 'バックグラウンドで書き出しをキューし、編集を続けられます',
        'zh': '将导出加入后台队列，让你继续编辑',
      }, 'Queue export in background so you can continue editing');

  String get exportShareDesc => _t({
        'es': 'Comparte la imagen y el sidecar XMP con otras apps',
        'de': 'Bild und XMP-Sidecar mit anderen Apps teilen',
        'fr': 'Partagez l\'image et le sidecar XMP avec d\'autres applications',
        'ja': '画像と XMP サイドカーを他のアプリと共有',
        'zh': '与其他应用分享图像和 XMP 边车文件',
      }, 'Share image and XMP sidecar with other apps');

  String get exportPresetCard => _t({
        'es': 'Exportar como tarjeta de preajuste (QR)',
        'de': 'Als Preset-Karte (QR) exportieren',
        'fr': 'Exporter en carte de préréglage (QR)',
        'ja': 'プリセットカード (QR) として書き出し',
        'zh': '导出为预设卡片 (QR)',
      }, 'Export as Preset Card (QR)');

  String get exportPresetCardDesc => _t({
        'es': 'Comparte el ajuste de color como una tarjeta QR con marca de agua para Instagram y Reddit',
        'de': 'Teile die Farbkorrektur als QR-Karte mit Wasserzeichen für Instagram und Reddit',
        'fr': 'Partagez le réglage de couleur sous forme de carte QR filigranée pour Instagram et Reddit',
        'ja': 'カラーグレードを透かし入り QR カードとして Instagram や Reddit で共有',
        'zh': '将调色分享为带水印的 QR 卡片，适用于 Instagram 和 Reddit',
      }, 'Share color grade as a watermarked QR card for Instagram & Reddit');

  String get exportSaveDestination => _t({
        'es': 'Destino de guardado',
        'de': 'Speicherziel',
        'fr': 'Destination d\'enregistrement',
        'ja': '保存先',
        'zh': '保存位置',
      }, 'Save Destination');

  String get exportQuickProfile => _t({
        'es': 'Perfil de exportación rápida',
        'de': 'Schnellexportprofil',
        'fr': 'Profil d\'export rapide',
        'ja': 'クイック書き出しプロファイル',
        'zh': '快速导出配置文件',
      }, 'Quick Export Profile');

  String get exportFilenameTemplate => _t({
        'es': 'Plantilla de nombre de archivo',
        'de': 'Dateinamen-Vorlage',
        'fr': 'Modèle de nom de fichier',
        'ja': 'ファイル名テンプレート',
        'zh': '文件名模板',
      }, 'Filename Template');

  String get exportGamutLabel => _t({
        'es': 'Gamut:',
        'de': 'Gamut:',
        'fr': 'Gamut :',
        'ja': '色域:',
        'zh': '色域：',
      }, 'Gamut:');

  String get exportBrandingWatermark => _t({
        'es': 'Marca y marca de agua',
        'de': 'Branding und Wasserzeichen',
        'fr': 'Marquage et filigrane',
        'ja': 'ブランド表示と透かし',
        'zh': '品牌标识与水印',
      }, 'Branding & Watermark');

  String get exportPositionLabel => _t({
        'es': 'Posición:',
        'de': 'Position:',
        'fr': 'Position :',
        'ja': '位置:',
        'zh': '位置：',
      }, 'Position:');

  String get settingsTileCacheLimit => _t({
        'es': 'Límite de caché LRU de mosaicos',
        'de': 'Kachel-LRU-Cache-Limit',
        'fr': 'Limite du cache LRU de tuiles',
        'ja': 'タイル LRU キャッシュ上限',
        'zh': '图块 LRU 缓存上限',
      }, 'Tile LRU Cache Limit');

  String get settingsPreviewCacheTitle => _t({
        'es': 'Caché de vistas previas en disco',
        'de': 'Vorschau-Festplattencache',
        'fr': 'Cache disque des aperçus',
        'ja': 'プレビューディスクキャッシュ',
        'zh': '预览磁盘缓存',
      }, 'Preview Disk Cache');

  String get settingsClearPreviewCache => _t({
        'es': 'Limpiar caché de vistas previas',
        'de': 'Vorschau-Cache leeren',
        'fr': 'Vider le cache des aperçus',
        'ja': 'プレビューキャッシュを消去',
        'zh': '清除预览缓存',
      }, 'Clear preview cache');

  String get settingsPreviewCacheCleared => _t({
        'es': 'Caché de vistas previas limpiada',
        'de': 'Vorschau-Cache geleert',
        'fr': 'Cache des aperçus vidé',
        'ja': 'プレビューキャッシュを消去しました',
        'zh': '预览缓存已清除',
      }, 'Preview cache cleared');

  String get settingsMaximumDimension => _t({
        'es': 'Dimensión máxima',
        'de': 'Maximale Dimension',
        'fr': 'Dimension maximale',
        'ja': '最大寸法',
        'zh': '最大尺寸',
      }, 'Maximum Dimension');

  String get settingsFdroidPrivacy => _t({
        'es': 'Garantía de privacidad de F-Droid',
        'de': 'F-Droid-Datenschutzgarantie',
        'fr': 'Garantie de confidentialité F-Droid',
        'ja': 'F-Droid プライバシー保証',
        'zh': 'F-Droid 隐私保障',
      }, 'F-Droid Privacy Guarantee');

  String get printGamutWarningBanner => _t({
        'es': 'ADVERTENCIA DE GAMUT',
        'de': 'GAMUT-WARNUNG',
        'fr': 'ALERTE DE GAMUT',
        'ja': '色域警告',
        'zh': '色域警告',
      }, 'GAMUT WARNING');

  String get printNoPhotoSelected => _t({
        'es': 'Ninguna foto seleccionada',
        'de': 'Kein Foto ausgewählt',
        'fr': 'Aucune photo sélectionnée',
        'ja': '写真が選択されていません',
        'zh': '未选择照片',
      }, 'No Photo Selected');

  String get workspaceAndControls => _t({
        'es': 'Espacio y controles',
        'de': 'Arbeitsbereich & Steuerelemente',
        'fr': 'Espace & contrôles',
        'ja': 'ワークスペースとコントロール',
        'zh': '工作区与控件',
      }, 'Workspace & Controls');

  String get workspaceAndControlsDesc => _t({
        'es': 'Mostrar, ocultar o fijar cualquier control integrado o de plugin',
        'de': 'Beliebige integrierte oder Plugin-Regler ein-/ausblenden oder anheften',
        'fr': 'Afficher, masquer ou épingler tout curseur intégré ou de plugin',
        'ja': '組み込みやプラグインのスライダーを表示・非表示・ピン留め',
        'zh': '显示、隐藏或固定任意内置或插件滑块',
      }, 'Show, hide, or pin any built-in or plugin slider');

  String get pluginAndControlStudio => _t({
        'es': 'Estudio de plugins y controles',
        'de': 'Plugin- & Steuerungs-Studio',
        'fr': 'Studio de plugins et contrôles',
        'ja': 'プラグイン＆コントロールスタジオ',
        'zh': '插件与控件工作室',
      }, 'Plugin & Control Studio');

  String get pluginAndControlStudioDesc => _t({
        'es': 'Crea controles personalizados de IA, fórmula o automatización',
        'de': 'Benutzerdefinierte KI-, Formel- oder Automations-Steuerelemente erstellen',
        'fr': 'Créer des contrôles personnalisés d’IA, formule ou automatisation',
        'ja': 'カスタムAI・数式・自動化コントロールを作成',
        'zh': '创建自定义 AI、公式或自动化控件',
      }, 'Create custom AI, formula, or automation controls');

  String galleryScanComplete(Object? p0) => _fmt({
        'es': 'Se escanearon {0} fotos: ¡No se encontraron duplicados!',
        'de': '{0} Fotos gescannt: Keine Duplikate gefunden!',
        'fr': '{0} photos analysées : aucun doublon trouvé !',
        'ja': '{0} 枚をスキャンしました。重複は見つかりませんでした！',
        'zh': '已扫描 {0} 张照片：未发现重复项！',
      }, 'Scanned {0} photos: No duplicates found!', [
        p0,
      ]);

  String galleryDuplicateGroups(Object? p0) => _fmt({
        'es': 'Grupos de duplicados ({0} duplicados)',
        'de': 'Duplikatgruppen ({0} Duplikate)',
        'fr': 'Groupes de doublons ({0} doublons)',
        'ja': '重複グループ（{0} 件の重複）',
        'zh': '重复项分组（{0} 个重复项）',
      }, 'Duplicate Groups ({0} duplicates)', [
        p0,
      ]);

  String galleryDuplicatesSelected(Object? p0) => _fmt({
        'es': '{0} duplicados seleccionados para revisar/accionar',
        'de': '{0} Duplikate zur Prüfung/Aktion ausgewählt',
        'fr': '{0} doublons sélectionnés pour révision/action',
        'ja': '確認・処理用に {0} 件の重複を選択しました',
        'zh': '已选择 {0} 个重复项以便审阅/处理',
      }, 'Selected {0} duplicates for review/action', [
        p0,
      ]);

  String galleryClusterLabel(Object? p0, Object? p1) => _fmt({
        'es': 'Grupo n.º {0} ({1} tomas)',
        'de': 'Cluster #{0} ({1} Aufnahmen)',
        'fr': 'Groupe n° {0} ({1} photos)',
        'ja': 'クラスター #{0}（{1} 枚）',
        'zh': '聚类 #{0}（{1} 张）',
      }, 'Cluster #{0} ({1} shots)', [
        p0,
        p1,
      ]);

  String galleryQualityCulling(Object? p0) => _fmt({
        'es': 'Selección por calidad ({0} marcados)',
        'de': 'Qualitätsauswahl ({0} markiert)',
        'fr': 'Sélection par qualité ({0} signalés)',
        'ja': '品質カリング（{0} 件を検出）',
        'zh': '质量筛选（{0} 个被标记）',
      }, 'Quality Culling ({0} flagged)', [
        p0,
      ]);

  String galleryTaggedCount(Object? p0) => _fmt({
        'es': '{0} fotos etiquetadas en el catálogo',
        'de': '{0} Fotos im Katalog markiert',
        'fr': '{0} photos étiquetées dans le catalogue',
        'ja': 'カタログで {0} 枚にタグ付けしました',
        'zh': '已在图库中标记 {0} 张照片',
      }, 'Tagged {0} photos in catalog', [
        p0,
      ]);

  String galleryAutoImported(Object? p0) => _fmt({
        'es': 'Nueva foto importada automáticamente: {0}',
        'de': 'Neues Foto automatisch importiert: {0}',
        'fr': 'Nouvelle photo importée automatiquement : {0}',
        'ja': '新しい写真を自動インポートしました: {0}',
        'zh': '已自动导入新照片：{0}',
      }, 'Auto-imported new photo: {0}', [
        p0,
      ]);

  String galleryWatchingFolder(Object? p0) => _fmt({
        'es': 'Vigilando la carpeta para importación automática: {0}',
        'de': 'Überwache Ordner auf Auto-Import: {0}',
        'fr': 'Surveillance du dossier pour l\'import automatique : {0}',
        'ja': '自動インポート用フォルダーを監視中: {0}',
        'zh': '正在监视文件夹以自动导入：{0}',
      }, 'Watching folder for auto-import: {0}', [
        p0,
      ]);

  String gallerySetColorLabel(Object? p0) => _fmt({
        'es': 'Definir etiqueta de color ({0} seleccionados)',
        'de': 'Farblabel festlegen ({0} ausgewählt)',
        'fr': 'Définir l\'étiquette de couleur ({0} sélectionnés)',
        'ja': 'カラーラベルを設定（{0} 件選択中）',
        'zh': '设置颜色标签（已选 {0} 项）',
      }, 'Set Color Label ({0} selected)', [
        p0,
      ]);

  String galleryErrorLoadingEdits(Object? p0) => _fmt({
        'es': 'Error al cargar las ediciones: {0}',
        'de': 'Fehler beim Laden der Bearbeitungen: {0}',
        'fr': 'Erreur lors du chargement des éditions : {0}',
        'ja': '編集の読み込みエラー: {0}',
        'zh': '加载编辑时出错：{0}',
      }, 'Error loading edits: {0}', [
        p0,
      ]);

  String galleryPrimaryAsset(Object? p0) => _fmt({
        'es': 'Principal: {0}',
        'de': 'Primär: {0}',
        'fr': 'Principal : {0}',
        'ja': 'メイン: {0}',
        'zh': '主图：{0}',
      }, 'Primary: {0}', [
        p0,
      ]);

  String exportDimensionsSummary(Object? p0, Object? p1, Object? p2, Object? p3) => _fmt({
        'es': '{0} • {1}×{2} px • {3}',
        'de': '{0} • {1}×{2} px • {3}',
        'fr': '{0} • {1}×{2} px • {3}',
        'ja': '{0} • {1}×{2} px • {3}',
        'zh': '{0} • {1}×{2} px • {3}',
      }, '{0} • {1}×{2} px • {3}', [
        p0,
        p1,
        p2,
        p3,
      ]);

  String exportQualityLabel(Object? p0) => _fmt({
        'es': 'Calidad: {0} %',
        'de': 'Qualität: {0} %',
        'fr': 'Qualité : {0} %',
        'ja': '品質: {0}%',
        'zh': '质量：{0}%',
      }, 'Quality: {0}%', [
        p0,
      ]);

  String exportHeadroomLabel(Object? p0) => _fmt({
        'es': 'Margen: +{0} EV',
        'de': 'Latenzreserve: +{0} EV',
        'fr': 'Marge : +{0} EV',
        'ja': 'ヘッドルーム: +{0} EV',
        'zh': '余量：+{0} EV',
      }, 'Headroom: +{0} EV', [
        p0,
      ]);

  String exportPeakHeadroomLabel(Object? p0) => _fmt({
        'es': 'Margen máximo: +{0} EV',
        'de': 'Maximale Latenzreserve: +{0} EV',
        'fr': 'Marge maximale : +{0} EV',
        'ja': '最大ヘッドルーム: +{0} EV',
        'zh': '峰值余量：+{0} EV',
      }, 'Peak Headroom: +{0} EV', [
        p0,
      ]);

  String exportResizeModeLabel(Object? p0, Object? p1) => _fmt({
        'es': '{0}: {1} px',
        'de': '{0}: {1} px',
        'fr': '{0} : {1} px',
        'ja': '{0}: {1} px',
        'zh': '{0}：{1} px',
      }, '{0}: {1} px', [
        p0,
        p1,
      ]);

  String exportPxLabel(Object? p0) => _fmt({
        'es': '{0} px',
        'de': '{0} px',
        'fr': '{0} px',
        'ja': '{0} px',
        'zh': '{0} px',
      }, '{0} px', [
        p0,
      ]);

  String exportScaleLabel(Object? p0) => _fmt({
        'es': 'Escala: {0} %',
        'de': 'Skalierung: {0} %',
        'fr': 'Échelle : {0} %',
        'ja': 'スケール: {0}%',
        'zh': '缩放：{0}%',
      }, 'Scale: {0}%', [
        p0,
      ]);

  String exportSharpenAmountLabel(Object? p0) => _fmt({
        'es': 'Cantidad: {0} %',
        'de': 'Betrag: {0} %',
        'fr': 'Quantité : {0} %',
        'ja': 'Amount: {0}%',
        'zh': '强度：{0}%',
      }, 'Amount: {0}%', [
        p0,
      ]);

  String exportSignatureOpacityLabel(Object? p0) => _fmt({
        'es': 'Opacidad: {0} %',
        'de': 'Deckkraft: {0} %',
        'fr': 'Opacité : {0} %',
        'ja': '不透明度: {0}%',
        'zh': '不透明度：{0}%',
      }, 'Opacity: {0}%', [
        p0,
      ]);

  String exportSignatureSizeLabel(Object? p0) => _fmt({
        'es': 'Tamaño: {0} %',
        'de': 'Größe: {0} %',
        'fr': 'Taille : {0} %',
        'ja': 'サイズ: {0}%',
        'zh': '大小：{0}%',
      }, 'Size: {0}%', [
        p0,
      ]);

  String exportSignatureMarginLabel(Object? p0) => _fmt({
        'es': 'Margen: {0} %',
        'de': 'Rand: {0} %',
        'fr': 'Marge : {0} %',
        'ja': '余白: {0}%',
        'zh': '边距：{0}%',
      }, 'Margin: {0}%', [
        p0,
      ]);

  String exportLogoFileLabel(Object? p0) => _fmt({
        'es': 'Archivo: {0}',
        'de': 'Datei: {0}',
        'fr': 'Fichier : {0}',
        'ja': 'ファイル: {0}',
        'zh': '文件：{0}',
      }, 'File: {0}', [
        p0,
      ]);

  String exportLogoScaleLabel(Object? p0) => _fmt({
        'es': 'Escala: {0} %',
        'de': 'Skalierung: {0} %',
        'fr': 'Échelle : {0} %',
        'ja': 'スケール: {0}%',
        'zh': '缩放：{0}%',
      }, 'Scale: {0}%', [
        p0,
      ]);

  String exportLogoOpacityLabel(Object? p0) => _fmt({
        'es': 'Opacidad: {0} %',
        'de': 'Deckkraft: {0} %',
        'fr': 'Opacité : {0} %',
        'ja': '不透明度: {0}%',
        'zh': '不透明度：{0}%',
      }, 'Opacity: {0}%', [
        p0,
      ]);

  String exportTiledOpacityLabel(Object? p0) => _fmt({
        'es': 'Opacidad: {0} %',
        'de': 'Deckkraft: {0} %',
        'fr': 'Opacité : {0} %',
        'ja': '不透明度: {0}%',
        'zh': '不透明度：{0}%',
      }, 'Opacity: {0}%', [
        p0,
      ]);

  String exportPreviewLabel(Object? p0) => _fmt({
        'es': 'Vista previa: {0}',
        'de': 'Vorschau: {0}',
        'fr': 'Aperçu : {0}',
        'ja': 'プレビュー: {0}',
        'zh': '预览：{0}',
      }, 'Preview: {0}', [
        p0,
      ]);

  String exportOpacityLabel(Object? p0) => _fmt({
        'es': 'Opacidad ({0} %):',
        'de': 'Deckkraft ({0} %):',
        'fr': 'Opacité ({0} %) :',
        'ja': '不透明度 ({0}%):',
        'zh': '不透明度（{0}%）：',
      }, 'Opacity ({0}%):', [
        p0,
      ]);

  String settingsAiActiveCount(Object? p0) => _fmt({
        'es': '{0} activos',
        'de': '{0} aktiv',
        'fr': '{0} actifs',
        'ja': '有効 {0} 件',
        'zh': '{0} 个已启用',
      }, '{0} Active', [
        p0,
      ]);

  String settingsActivityLogCount(Object? p0) => _fmt({
        'es': 'Registro de actividad ({0} eventos)',
        'de': 'Aktivitätsprotokoll ({0} Ereignisse)',
        'fr': 'Journal d\'activité ({0} événements)',
        'ja': '操作履歴（{0} 件）',
        'zh': '活动日志（{0} 个事件）',
      }, 'Activity Log ({0} events)', [
        p0,
      ]);

  String printPdfGenerated(Object? p0) => _fmt({
        'es': 'PDF generado correctamente ({0} KB)',
        'de': 'PDF erfolgreich erzeugt ({0} KB)',
        'fr': 'PDF généré avec succès ({0} Ko)',
        'ja': 'PDF を生成しました ({0} KB)',
        'zh': 'PDF 生成成功（{0} KB）',
      }, 'PDF Generated successfully ({0} KB)', [
        p0,
      ]);

  String printPdfFailed(Object? p0) => _fmt({
        'es': 'Error al generar el PDF: {0}',
        'de': 'PDF konnte nicht erzeugt werden: {0}',
        'fr': 'Échec de la génération du PDF : {0}',
        'ja': 'PDF の生成に失敗しました: {0}',
        'zh': '生成 PDF 失败：{0}',
      }, 'Failed to generate PDF: {0}', [
        p0,
      ]);

  String printPageIndicator(Object? p0, Object? p1) => _fmt({
        'es': 'Página {0} de {1}',
        'de': 'Seite {0} von {1}',
        'fr': 'Page {0} sur {1}',
        'ja': 'ページ {0} / {1}',
        'zh': '第 {0} 页，共 {1} 页',
      }, 'Page {0} of {1}', [
        p0,
        p1,
      ]);

  String printRowsLabel(Object? p0) => _fmt({
        'es': 'Filas: {0}',
        'de': 'Zeilen: {0}',
        'fr': 'Lignes : {0}',
        'ja': '行: {0}',
        'zh': '行数：{0}',
      }, 'Rows: {0}', [
        p0,
      ]);

  String printColumnsLabel(Object? p0) => _fmt({
        'es': 'Columnas: {0}',
        'de': 'Spalten: {0}',
        'fr': 'Colonnes : {0}',
        'ja': '列: {0}',
        'zh': '列数：{0}',
      }, 'Columns: {0}', [
        p0,
      ]);

  String printAllMarginsLabel(Object? p0) => _fmt({
        'es': 'Todos los márgenes: {0} mm',
        'de': 'Alle Ränder: {0} mm',
        'fr': 'Toutes les marges : {0} mm',
        'ja': 'すべての余白: {0} mm',
        'zh': '所有边距：{0} mm',
      }, 'All Margins: {0} mm', [
        p0,
      ]);

  String galleryDuplicateEntry(Object? p0, Object? p1) => _fmt({
        'es': '{0} (dif: {1})',
        'de': '{0} (Diff: {1})',
        'fr': '{0} (diff : {1})',
        'ja': '{0} (差分: {1})',
        'zh': '{0}（差异：{1}）',
      }, '{0} (diff: {1})', [
        p0,
        p1,
      ]);

  String exportTitleWithFormat(Object? p0, Object? p1, Object? p2) => _fmt({
        'es': 'Exportar {0} ({1}×{2})',
        'de': '{0} ({1}×{2})',
        'fr': 'Exporter {0} ({1}×{2})',
        'ja': '{0} ({1}×{2})',
        'zh': '导出 {0}（{1}×{2}）',
      }, 'Export {0} ({1}×{2})', [
        p0,
        p1,
        p2,
      ]);

  String printConfigSummary(Object? p0, Object? p1) => _fmt({
        'es': '{0} · {1}',
        'de': '{0} · {1}',
        'fr': '{0} · {1}',
        'ja': '{0} · {1}',
        'zh': '{0} · {1}',
      }, '{0} · {1}', [
        p0,
        p1,
      ]);
  static const LocalizationsDelegate<AppStrings> delegate =
      _AppStringsDelegate();
}

class _AppStringsDelegate extends LocalizationsDelegate<AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => AppStrings.supportedLocales.any(
        (supported) => supported.languageCode == locale.languageCode,
      );

  @override
  Future<AppStrings> load(Locale locale) =>
      SynchronousFuture<AppStrings>(AppStrings(locale));

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}
