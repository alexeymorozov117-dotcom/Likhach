import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:mobile_scanner/mobile_scanner.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LikhachApp());
}

// ======================= АВТОНОМНЫЕ ОНЛАЙН-МОЗГИ ЛИХАЧА =======================
class LikhachBrain {
  static final _rnd = Random();

  static const _greetings = [
    'О, привет! Лихач на связи! Что сегодня ловим по акции — кофе, пельмени или шампунь за полцены?',
    'Салют! Кошелёк к бою готов? Пиши товар, кидай штрихкод или вес с ценой — мигом посчитаю, где выгоднее!',
    'Здорово! Зашёл по адресу: я уже прочесал полки Магнита, Пятёрочки и Чижика. Что будем искать?',
  ];

  static const _offTopicReplies = [
    'Ого, вопрос интересный, но я ж торговый лис — меня заточили только под скидки, акции и цены в Магните, Пятёрочке и Чижике! Спроси лучше, почём сейчас гречка или порошок 😉',
    'Эх, в погоде и политике я как кот в бухгалтерии — ноль без палочки! Зато где урвать кофе или вкусняшки со скидкой 40% — это ко мне!',
    'Я бы поболтал об этом, да касса ждёт! Я умею только искать акции, сканировать штрихкоды и выводить магазины на чистую воду по цене за килограмм.',
  ];

  static Future<String> ask({
    required String prompt,
    required List<String> cards,
  }) async {
    final clean = prompt.trim();
    final low = clean.toLowerCase();

    if (RegExp(r'^(привет|здравствуй|хай|салют|ку|добрый день|добрый вечер|доброе утро|как дела|ты кто|кто ты)[!?. ]*$').hasMatch(low)) {
      return _greetings[_rnd.nextInt(_greetings.length)];
    }

    if (low.contains('спасибо') || low.contains('благодарю') || low.contains('красавчик') || low.contains('молодец')) {
      return 'Всегда пожалуйста! Сэкономленный рубль — как найденный, только приятнее 😉 Обращайся, если ещё что-то присмотришь!';
    }

    // 1. Проверка штрихкода (8 или 13 цифр)
    final barcodeMatch = RegExp(r'\b(\d{8}|\d{12,14})\b').firstMatch(clean);
    if (barcodeMatch != null) {
      final code = barcodeMatch.group(1)!;
      return await _lookupBarcodeAndPrices(code, cards);
    }

    // 2. Сравнение цен за вес/объём (если в тексте есть числа и г/кг/мл/л/руб)
    final unitCalc = _tryCalculateUnitPrice(clean);
    if (unitCalc != null) {
      return unitCalc;
    }

    // 3. Проверка на явный оффтоп (погода, анекдоты, домашнее задание, игры)
    if (RegExp(r'\b(погода|анекдот|уроки|алгебра|физика|история|майнкрафт|gta|футбол|президент|гороскоп)\b').hasMatch(low)) {
      return _offTopicReplies[_rnd.nextInt(_offTopicReplies.length)];
    }

    // 4. Живой онлайн-поиск актуальных цен и акций по 5 сетям
    return await _searchLiveDeals(clean, cards);
  }

  static String? _tryCalculateUnitPrice(String text) {
    final low = text.toLowerCase();
    // Ищем шаблоны вроде "450 г за 189" или "189 руб 450 г"
    final pairRegex = RegExp(r'(\d+(?:[.,]\d+)?)\s*(г|гр|кг|мл|л|шт)\b[^0-9]{0,15}(\d+(?:[.,]\d+)?)\s*(?:р|руб|₽)?');
    final matches = pairRegex.allMatches(low).toList();

    if (matches.isEmpty) return null;

    final buf = StringBuffer('🧮 **Включаю калькулятор честной цены!**\n\n');
    double? bestUnit;
    int bestIndex = 0;

    for (int i = 0; i < matches.length; i++) {
      final m = matches[i];
      double qty = double.parse(m.group(1)!.replaceAll(',', '.'));
      final unit = m.group(2)!;
      final price = double.parse(m.group(3)!.replaceAll(',', '.'));

      String baseLabel = '1 кг';
      double normQty = qty;
      if (unit == 'г' || unit == 'гр') {
        normQty = qty / 1000.0;
        baseLabel = '1 кг';
      } else if (unit == 'кг') {
        baseLabel = '1 кг';
      } else if (unit == 'мл') {
        normQty = qty / 1000.0;
        baseLabel = '1 л';
      } else if (unit == 'л') {
        baseLabel = '1 л';
      } else {
        baseLabel = '1 шт.';
      }

      if (normQty <= 0) continue;
      final perBase = price / normQty;
      buf.writeln('• Вариант ${i + 1}: **$price ₽** за $qty $unit → выйдет **${perBase.toStringAsFixed(2)} ₽ за $baseLabel**');

      if (bestUnit == null || perBase < bestUnit) {
        bestUnit = perBase;
        bestIndex = i + 1;
      }
    }

    if (matches.length > 1 && bestUnit != null) {
      buf.writeln('\n🏆 **Вердикт Лихача:** бери **Вариант $bestIndex** — там самая честная цена (${bestUnit.toStringAsFixed(2)} ₽)! Не дай маркетологам себя обхитрить 😉');
    } else if (bestUnit != null) {
      buf.writeln('\n💡 Запомни эту цифру (**${bestUnit.toStringAsFixed(2)} ₽**) и сравни с ценником на соседней полке!');
    }
    return buf.toString();
  }
  static Future<String> _lookupBarcodeAndPrices(String code, List<String> cards) async {
    String productName = '';
    String brand = '';

    try {
      final uri = Uri.parse('https://openfoodfacts.org');
      final res = await http.get(uri, headers: {'User-Agent': 'LikhachApp/1.0'}).timeout(const Duration(seconds: 7));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body);
        if (data['status'] == 1 && data['product'] != null) {
          final p = data['product'];
          productName = (p['product_name_ru'] ?? p['product_name'] ?? '').toString().trim();
          brand = (p['brands'] ?? '').toString().trim();
        }
      }
    } catch (_) {}

    if (productName.isNotEmpty) {
      final fullTitle = brand.isNotEmpty ? '$productName ($brand)' : productName;
      final deals = await _searchLiveDeals(fullTitle, cards);
      return '📦 **Штрихкод `$code` опознан!**\nЭто: **$fullTitle**\n\n$deals';
    } else {
      final deals = await _searchLiveDeals(code, cards);
      return '🔍 **Штрихкод `$code`** пока не засветился в открытой базе, но я уже пробил его по каталогам магазинов:\n\n$deals';
    }
  }

  static Future<String> _searchLiveDeals(String query, List<String> cards) async {
    final cleanQuery = query
        .replaceAll(RegExp(r'(сколько стоит|почем|почём|найди|скидки на|акции на|цена на|где дешевле)', caseSensitive: false), '')
        .trim();
    final target = cleanQuery.isEmpty ? query : cleanQuery;
    final encoded = Uri.encodeComponent(target);

    final snippets = <String>[];
    final foundPrices = <double>[];

    try {
      // Живой запрос в сеть за актуальными ценами и акциями РФ
      final searchUrl = Uri.parse('https://duckduckgo.com{Uri.encodeComponent("$target цена акция магнит пятерочка чижик руб")}');
      final res = await http.get(searchUrl, headers: {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36',
      }).timeout(const Duration(seconds: 8));

      if (res.statusCode == 200) {
        final body = res.body;
        final snippetMatches = RegExp(r'class="result__snippet"[^>]*>(.*?)<\/a>', dotAll: true).allMatches(body);
        for (final m in snippetMatches.take(5)) {
          final rawText = m.group(1)!
              .replaceAll(RegExp(r'<[^>]*>'), ' ')
              .replaceAll('&quot;', '"')
              .replaceAll('&amp;', '&')
              .replaceAll('&#x27;', "'")
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (rawText.length > 15) {
            snippets.add(rawText);
            for (final pm in RegExp(r'(\d{2,5}(?:[.,]\d{1,2})?)\s*(?:₽|руб\.?)').allMatches(rawText)) {
              final val = double.tryParse(pm.group(1)!.replaceAll(',', '.'));
              if (val != null && val >= 10 && val <= 50000) {
                foundPrices.add(val);
              }
            }
          }
        }
      }
    } catch (_) {}

    final buf = StringBuffer();
    buf.writeln('🛒 **Мониторинг цен по запросу «$target»:**\n');

    if (foundPrices.isNotEmpty) {
      foundPrices.sort();
      final minP = foundPrices.first;
      final maxP = foundPrices.last;
      buf.writeln('💰 **Свежие ценники из сети:** от **${minP.toStringAsFixed(0)} ₽**${maxP > minP ? ' до **${maxP.toStringAsFixed(0)} ₽**' : ''}');
    }

    if (snippets.isNotEmpty) {
      buf.writeln('\n📡 **Что нашлось прямо сейчас в каталогах:**');
      for (final s in snippets.take(3)) {
        buf.writeln('• $s');
      }
    } else {
      buf.writeln('📡 Прямые каталоги сейчас загружены, поэтому лови прямые кнопки поиска по всем 5 сетям — там цены обновляются каждую минуту:');
    }

    buf.writeln('\n🔗 **Проверить наличие и скидку в один клик:**');
    buf.writeln('• [Магнит](https://magnit.ru) | [Магнит Косметик](https://magnit.ru) | [Магнит Аптека](https://magnit.ru)');
    buf.writeln('• [Пятёрочка](https://5ka.ru) | [Чижик](https://chizhik.club)');
    buf.writeln('• [Едадил (все акции рядом)](https://edadeal.ru)');

    if (cards.isNotEmpty) {
      buf.writeln('\n💳 **Твои карты в деле (${cards.join(", ")}):** не забудь пикнуть на кассе — спишешь бонусы или поймаешь жёлтый ценник!');
    } else {
      buf.writeln('\n💡 *Совет Лихача:* добавь свои карты лояльности в Настройках — буду напоминать о них перед покупкой!');
    }

    return buf.toString();
  }
}
// ======================= МОДЕЛЬ ЧАТА И ХРАНИЛИЩЕ =======================
class ChatSession {
  String id;
  String title;
  List<Map<String, String>> messages;

  ChatSession({required this.id, required this.title, required this.messages});

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'messages': messages,
      };

  factory ChatSession.fromJson(Map<String, dynamic> json) => ChatSession(
        id: json['id'] ?? DateTime.now().millisecondsSinceEpoch.toString(),
        title: json['title'] ?? 'Чат 1',
        messages: (json['messages'] as List<dynamic>? ?? [])
            .map((e) => Map<String, String>.from(e as Map))
            .toList(),
      );
}

class LikhachApp extends StatefulWidget {
  const LikhachApp({super.key});

  @override
  State<LikhachApp> createState() => _LikhachAppState();
}

class _LikhachAppState extends State<LikhachApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  String? _pinCode;
  bool _unlocked = false;
  List<String> _loyaltyCards = [];
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    final prefs = await SharedPreferences.getInstance();
    final themeStr = prefs.getString('theme_mode') ?? 'dark';
    final pin = prefs.getString('pin_code');
    final cards = prefs.getStringList('loyalty_cards') ?? [];

    setState(() {
      _themeMode = themeStr == 'light'
          ? ThemeMode.light
          : themeStr == 'system'
              ? ThemeMode.system
              : ThemeMode.dark;
      _pinCode = (pin != null && pin.isNotEmpty) ? pin : null;
      _unlocked = _pinCode == null;
      _loyaltyCards = cards;
      _loaded = true;
    });
  }

  Future<void> _updateTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'theme_mode',
      mode == ThemeMode.light
          ? 'light'
          : mode == ThemeMode.system
              ? 'system'
              : 'dark',
    );
    setState(() => _themeMode = mode);
  }

  Future<void> _updatePin(String? newPin) async {
    final prefs = await SharedPreferences.getInstance();
    if (newPin == null || newPin.isEmpty) {
      await prefs.remove('pin_code');
    } else {
      await prefs.setString('pin_code', newPin);
    }
    setState(() => _pinCode = (newPin != null && newPin.isNotEmpty) ? newPin : null);
  }

  Future<void> _updateCards(List<String> cards) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('loyalty_cards', cards);
    setState(() => _loyaltyCards = cards);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    final darkTheme = ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF14111D),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFFFD54F),
        secondary: Color(0xFF9C27B0),
        surface: Color(0xFF1E192B),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF14111D),
        elevation: 0,
      ),
    );

    final lightTheme = ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF6F4FA),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF6A1B9A),
        secondary: Color(0xFFFFB300),
        surface: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFFF6F4FA),
        foregroundColor: Colors.black87,
        elevation: 0,
      ),
    );

    return MaterialApp(
      title: 'Лихач',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      theme: lightTheme,
      darkTheme: darkTheme,
      home: _unlocked
          ? MainChatScreen(
              themeMode: _themeMode,
              onThemeChanged: _updateTheme,
              pinCode: _pinCode,
              onPinChanged: _updatePin,
              loyaltyCards: _loyaltyCards,
              onCardsChanged: _updateCards,
            )
          : PinLockScreen(
              expectedPin: _pinCode!,
              onSuccess: () => setState(() => _unlocked = true),
            ),
    );
  }
}

class PinLockScreen extends StatefulWidget {
  final String expectedPin;
  final VoidCallback onSuccess;
  const PinLockScreen({super.key, required this.expectedPin, required this.onSuccess});

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  final _ctrl = TextEditingController();
  String _err = '';

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock_outline, size: 54, color: Color(0xFFFFD54F)),
              const SizedBox(height: 16),
              const Text('Введи ПИН-код Лихача', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              const SizedBox(height: 16),
              TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 6,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, letterSpacing: 8),
                decoration: const InputDecoration(border: OutlineInputBorder(), hintText: '••••'),
                onChanged: (v) {
                  if (v == widget.expectedPin) widget.onSuccess();
                },
              ),
              if (_err.isNotEmpty) Text(_err, style: const TextStyle(color: Colors.redAccent)),
              const SizedBox(height: 8),
              ElevatedButton(
                onPressed: () {
                  if (_ctrl.text == widget.expectedPin) {
                    widget.onSuccess();
                  } else {
                    setState(() => _err = 'Неверный ПИН-код');
                  }
                },
                child: const Text('Войти'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
// ======================= ГЛАВНЫЙ ЭКРАН ЧАТА =======================
class MainChatScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String? pinCode;
  final ValueChanged<String?> onPinChanged;
  final List<String> loyaltyCards;
  final ValueChanged<List<String>> onCardsChanged;

  const MainChatScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    required this.pinCode,
    required this.onPinChanged,
    required this.loyaltyCards,
    required this.onCardsChanged,
  });

  @override
  State<MainChatScreen> createState() => _MainChatScreenState();
}

class _MainChatScreenState extends State<MainChatScreen> {
  final List<ChatSession> _chats = [];
  int _currentIndex = 0;
  final _inputCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  bool _isLoading = false;

  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    _initTts();
    _loadChats();
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('ru-RU');
    await _tts.setSpeechRate(0.52);
  }

  Future<void> _loadChats() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('saved_chats_v2');
    if (raw != null && raw.isNotEmpty) {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => ChatSession.fromJson(e as Map<String, dynamic>))
          .toList();
      if (list.isNotEmpty) {
        setState(() {
          _chats.addAll(list);
          _currentIndex = 0;
        });
        return;
      }
    }
    _createNewChat(save: true);
  }

  Future<void> _saveChats() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('saved_chats_v2', jsonEncode(_chats.map((c) => c.toJson()).toList()));
  }

  String _nextChatName() {
    int num = 1;
    final existing = _chats.map((c) => c.title.trim()).toSet();
    while (existing.contains('Чат $num')) {
      num++;
    }
    return 'Чат $num';
  }

  void _createNewChat({bool save = true}) {
    final newChat = ChatSession(
      id: DateTime.now().millisecondsSinceEpoch.toString(),
      title: _nextChatName(),
      messages: [
        {
          'role': 'bot',
          'text':
              'Привет! Я **Лихач** — твой личный охотник за скидками в Магните, Пятёрочке и Чижике!\n\nНапиши любой товар, наведи камеру на штрихкод или вбей две цены с весом — сразу посчитаю, где выгоднее!',
        }
      ],
    );
    setState(() {
      _chats.insert(0, newChat);
      _currentIndex = 0;
    });
    if (save) _saveChats();
  }

  Future<void> _renameChat(int index) async {
    final ctrl = TextEditingController(text: _chats[index].title);
    final newName = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Переименовать чат'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Введите название чата'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Отмена')),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
    if (newName != null && newName.isNotEmpty) {
      setState(() => _chats[index].title = newName);
      _saveChats();
    }
  }

  Future<void> _deleteChat(int index) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Удалить чат?'),
        content: Text('Чат «${_chats[index].title}» будет удалён без возможности восстановления.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Удалить', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
    if (confirm != true) return;

    setState(() {
      _chats.removeAt(index);
      if (_chats.isEmpty) {
        _createNewChat(save: false);
      } else if (_currentIndex >= _chats.length) {
        _currentIndex = _chats.length - 1;
      }
    });
    _saveChats();
  }

  Future<void> _sendMessage([String? presetText]) async {
    final text = (presetText ?? _inputCtrl.text).trim();
    if (text.isEmpty || _isLoading) return;

    if (presetText == null) _inputCtrl.clear();

    setState(() {
      _chats[_currentIndex].messages.add({'role': 'user', 'text': text});
      _isLoading = true;
    });
    _saveChats();
    _scrollToBottom();

    final reply = await LikhachBrain.ask(
      prompt: text,
      cards: widget.loyaltyCards,
    );

    if (!mounted) return;
    setState(() {
      _chats[_currentIndex].messages.add({'role': 'bot', 'text': reply});
      _isLoading = false;
    });
    _saveChats();
    _scrollToBottom();
  }

  void _scrollToBottom() {
    Future.delayed(const Duration(milliseconds: 120), () {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _toggleVoice() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }
    final ok = await _speech.initialize();
    if (!ok) return;
    setState(() => _isListening = true);
    await _speech.listen(
      localeId: 'ru_RU',
      onResult: (res) {
        setState(() => _inputCtrl.text = res.recognizedWords);
        if (res.finalResult) {
          setState(() => _isListening = false);
          _sendMessage();
        }
      },
    );
  }

  void _openScanner() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Сканер штрихкода')),
          body: MobileScanner(
            onDetect: (capture) {
              final barcodes = capture.barcodes;
              if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
                final code = barcodes.first.rawValue!;
                Navigator.pop(context);
                _sendMessage(code);
              }
            },
          ),
        ),
      ),
    );
  }

  void _openSettings() {
    final cardCtrl = TextEditingController();
    final pinCtrl = TextEditingController(text: widget.pinCode ?? '');

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => Padding(
          padding: EdgeInsets.fromLTRB(20, 20, 20, MediaQuery.of(ctx).viewInsets.bottom + 24),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Настройки Лихача', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 16),
                const Text('Тема оформления', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                SegmentedButton<ThemeMode>(
                  segments: const [
                    ButtonSegment(value: ThemeMode.dark, label: Text('Тёмная')),
                    ButtonSegment(value: ThemeMode.light, label: Text('Светлая')),
                    ButtonSegment(value: ThemeMode.system, label: Text('Системная')),
                  ],
                  selected: {widget.themeMode},
                  onSelectionChanged: (s) {
                    widget.onThemeChanged(s.first);
                    setModalState(() {});
                  },
                ),
                const SizedBox(height: 18),
                const Text('ПИН-код на вход (оставь пустым, чтобы отключить)', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: pinCtrl,
                        keyboardType: TextInputType.number,
                        maxLength: 6,
                        decoration: const InputDecoration(
                          hintText: 'Например: 1234',
                          border: OutlineInputBorder(),
                          counterText: '',
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () {
                        widget.onPinChanged(pinCtrl.text.trim());
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Настройка ПИН-кода обновлена')),
                        );
                      },
                      child: const Text('Сохранить'),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                const Text('Мои карты лояльности', style: TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: widget.loyaltyCards
                      .map((c) => Chip(
                            label: Text(c),
                            onDeleted: () {
                              final updated = List<String>.from(widget.loyaltyCards)..remove(c);
                              widget.onCardsChanged(updated);
                              setModalState(() {});
                            },
                          ))
                      .toList(),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: cardCtrl,
                        decoration: const InputDecoration(
                          hintText: 'Магнит, Пятёрочка, Х5 Клуб...',
                          border: OutlineInputBorder(),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    ElevatedButton(
                      onPressed: () {
                        final val = cardCtrl.text.trim();
                        if (val.isNotEmpty) {
                          final updated = List<String>.from(widget.loyaltyCards)..add(val);
                          widget.onCardsChanged(updated);
                          cardCtrl.clear();
                          setModalState(() {});
                        }
                      },
                      child: const Text('Добавить'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentChat = _chats.isEmpty ? null : _chats[_currentIndex];

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: currentChat == null ? null : () => _renameChat(_currentIndex),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Flexible(
                child: Text(
                  currentChat?.title ?? 'Чат 1',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
              const SizedBox(width: 6),
              const Icon(Icons.edit, size: 16),
            ],
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Удалить этот чат',
            icon: const Icon(Icons.delete_outline, color: Colors.redAccent),
            onPressed: currentChat == null ? null : () => _deleteChat(_currentIndex),
          ),
          IconButton(
            tooltip: 'Настройки',
            icon: const Icon(Icons.more_vert),
            onPressed: _openSettings,
          ),
        ],
      ),
      drawer: Drawer(
        child: SafeArea(
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.add_circle, color: Color(0xFFFFD54F), size: 30),
                title: const Text('Новый чат', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                onTap: () {
                  Navigator.pop(context);
                  _createNewChat(save: true);
                },
              ),
              const Divider(),
              Expanded(
                child: ListView.builder(
                  itemCount: _chats.length,
                  itemBuilder: (ctx, i) {
                    final chat = _chats[i];
                    final selected = i == _currentIndex;
                    return ListTile(
                      selected: selected,
                      leading: const Icon(Icons.chat_bubble_outline),
                      title: Text(chat.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      onTap: () {
                        setState(() => _currentIndex = i);
                        Navigator.pop(context);
                      },
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.edit_outlined, size: 20),
                            tooltip: 'Переименовать',
                            onPressed: () => _renameChat(i),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                            tooltip: 'Удалить',
                            onPressed: () => _deleteChat(i),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      body: Column(
        children: [
          Expanded(
            child: ListView.builder(
              controller: _scrollCtrl,
              padding: const EdgeInsets.all(14),
              itemCount: (currentChat?.messages.length ?? 0) + (_isLoading ? 1 : 0),
              itemBuilder: (ctx, i) {
                if (_isLoading && i == currentChat!.messages.length) {
                  return const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.all(12),
                      child: Text('Лихач проверяет свежие цены и акции...'),
                    ),
                  );
                }
                final msg = currentChat!.messages[i];
                final isUser = msg['role'] == 'user';
                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(14),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.84),
                    decoration: BoxDecoration(
                      color: isUser
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          msg['text'] ?? '',
                          style: TextStyle(
                            color: isUser
                                ? (Theme.of(context).brightness == Brightness.dark ? Colors.black : Colors.white)
                                : null,
                            fontSize: 15,
                            height: 1.38,
                          ),
                        ),
                        if (!isUser) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => _tts.speak(msg['text'] ?? ''),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.volume_up_outlined, size: 18),
                                ),
                              ),
                              const SizedBox(width: 10),
                              InkWell(
                                onTap: () {
                                  Clipboard.setData(ClipboardData(text: msg['text'] ?? ''));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Ответ скопирован')),
                                  );
                                },
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(Icons.copy_outlined, size: 18),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Row(
                children: [
                  IconButton(
                    icon: const Icon(Icons.qr_code_scanner),
                    tooltip: 'Сканировать штрихкод',
                    onPressed: _openScanner,
                  ),
                  IconButton(
                    icon: Icon(_isListening ? Icons.mic : Icons.mic_none,
                        color: _isListening ? Colors.redAccent : null),
                    tooltip: 'Голосовой ввод',
                    onPressed: _toggleVoice,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: 'Товар, штрихкод или вес и цена...',
                        filled: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  CircleAvatar(
                    backgroundColor: Theme.of(context).colorScheme.primary,
                    child: IconButton(
                      icon: Icon(Icons.send,
                          color: Theme.of(context).brightness == Brightness.dark ? Colors.black : Colors.white),
                      onPressed: () => _sendMessage(),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
