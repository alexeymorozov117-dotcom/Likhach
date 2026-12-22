import 'dart:convert';
import 'dart:io';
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

class LikhachApp extends StatefulWidget {
  const LikhachApp({super.key});

  @override
  State<LikhachApp> createState() => _LikhachAppState();
}

class _LikhachAppState extends State<LikhachApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  String? _pinCode;
  bool _isLocked = false;
  int _savedMoney = 0;
  String _gigaChatAuthKey = '';
  List<String> _loyaltyCards = ['Карта Магнит', 'Х5 Клуб (Пятёрочка)'];

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    setState(() {
      final themeStr = prefs.getString('theme') ?? 'dark';
      if (themeStr == 'light') {
        _themeMode = ThemeMode.light;
      } else if (themeStr == 'system') {
        _themeMode = ThemeMode.system;
      } else {
        _themeMode = ThemeMode.dark;
      }

      _pinCode = prefs.getString('pin_code');
      if (_pinCode != null && _pinCode!.length == 4) {
        _isLocked = true;
      }
      _savedMoney = prefs.getInt('saved_money') ?? 0;
      _gigaChatAuthKey = prefs.getString('gigachat_key') ?? '';
      final cards = prefs.getStringList('loyalty_cards');
      if (cards != null && cards.isNotEmpty) {
        _loyaltyCards = cards;
      }
    });
  }

  Future<void> _changeTheme(ThemeMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    String val = 'dark';
    if (mode == ThemeMode.light) val = 'light';
    if (mode == ThemeMode.system) val = 'system';
    await prefs.setString('theme', val);
    setState(() => _themeMode = mode);
  }

  Future<void> _setPin(String newPin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('pin_code', newPin);
    setState(() => _pinCode = newPin);
  }

  Future<void> _saveApiKey(String key) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('gigachat_key', key.trim());
    setState(() => _gigaChatAuthKey = key.trim());
  }

  Future<void> _addSavings(int amount) async {
    final prefs = await SharedPreferences.getInstance();
    final updated = _savedMoney + amount;
    await prefs.setInt('saved_money', updated);
    setState(() => _savedMoney = updated);
  }

  Future<void> _updateCards(List<String> cards) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('loyalty_cards', cards);
    setState(() => _loyaltyCards = cards);
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Лихач',
      debugShowCheckedModeBanner: false,
      themeMode: _themeMode,
      // Светлая тема: белый фон, чёрный текст, серое поле ввода
      theme: ThemeData(
        brightness: Brightness.light,
        scaffoldBackgroundColor: Colors.white,
        primaryColor: Colors.amber,
        appBarTheme: const AppBarTheme(
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          elevation: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: Colors.grey.shade300,
          hintStyle: TextStyle(color: Colors.grey.shade700),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Colors.black, fontSize: 16),
        ),
      ),
      // Тёмная тема: тёмно-фиолетовый фон, белый текст, светло-фиолетовое поле ввода
      darkTheme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF1E0B36),
        primaryColor: Colors.amber,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF1E0B36),
          foregroundColor: Colors.white,
          elevation: 1,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: const Color(0xFF5A328A),
          hintStyle: const TextStyle(color: Colors.white70),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(24),
            borderSide: BorderSide.none,
          ),
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: Colors.white, fontSize: 16),
        ),
      ),
      home: _isLocked && _pinCode != null
          ? PinLockScreen(
              correctPin: _pinCode!,
              onUnlocked: () => setState(() => _isLocked = false),
            )
          : MainChatScreen(
              themeMode: _themeMode,
              onThemeChanged: _changeTheme,
              pinCode: _pinCode,
              onPinChanged: _setPin,
              savedMoney: _savedMoney,
              onAddSavings: _addSavings,
              loyaltyCards: _loyaltyCards,
              onUpdateCards: _updateCards,
              apiKey: _gigaChatAuthKey,
              onSaveApiKey: _saveApiKey,
            ),
    );
  }
}

class PinLockScreen extends StatefulWidget {
  final String correctPin;
  final VoidCallback onUnlocked;

  const PinLockScreen({
    super.key,
    required this.correctPin,
    required this.onUnlocked,
  });

  @override
  State<PinLockScreen> createState() => _PinLockScreenState();
}

class _PinLockScreenState extends State<PinLockScreen> {
  final TextEditingController _ctrl = TextEditingController();
  String _error = '';

  void _verify() {
    if (_ctrl.text == widget.correctPin) {
      widget.onUnlocked();
    } else {
      setState(() => _error = 'Неверный ПИН-код!');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24.0),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.lock, size: 64, color: Colors.amber),
              const SizedBox(height: 16),
              const Text(
                'Вход в Лихач',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              TextField(
                controller: _ctrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                textAlign: TextAlign.center,
                decoration: const InputDecoration(hintText: 'Введите 4 цифры'),
              ),
              if (_error.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error, style: const TextStyle(color: Colors.redAccent)),
                ),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.amber,
                  foregroundColor: Colors.black,
                ),
                onPressed: _verify,
                child: const Text('Войти', style: TextStyle(fontWeight: FontWeight.bold)),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
// Модели данных для чатов
class ChatMessage {
  final String text;
  final bool isUser;

  ChatMessage({required this.text, required this.isUser});
}

class ChatSession {
  String title;
  List<ChatMessage> messages;

  ChatSession({required this.title, required this.messages});
}

// Мозги Лихача: GigaChat API + чтение сайтов магазинов + юмор и советы
class LikhachBrain {
  static String? _cachedToken;
  static DateTime? _tokenExpiry;

  // Разрешённые сайты магазинов
  static const List<String> storeUrls = [
    'https://magnit.ru',
    'https://magnit.ru',
    'https://5ka.ru',
    'https://chizhik.club',
  ];

  // Получаем временный токен доступа GigaChat по Authorization Key
  static Future<String?> _getAccessToken(String authKey) async {
    if (_cachedToken != null &&
        _tokenExpiry != null &&
        DateTime.now().isBefore(_tokenExpiry!)) {
      return _cachedToken;
    }

    try {
      // Отключаем строгую проверку сертификата Минцифры на старых Android
      final client = HttpClient()
        ..badCertificateCallback = (cert, host, port) => true;

      final request = await client.postUrl(
        Uri.parse('https://sberbank.ru'),
      );
      request.headers.set('Content-Type', 'application/x-www-form-urlencoded');
      request.headers.set('Accept', 'application/json');
      request.headers.set('RqUID', DateTime.now().millisecondsSinceEpoch.toString());
      request.headers.set('Authorization', 'Basic $authKey');
      request.write('scope=GIGACHAT_API_PERS');

      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body);
        _cachedToken = data['access_token'];
        _tokenExpiry = DateTime.now().add(const Duration(minutes: 25));
        return _cachedToken;
      }
    } catch (_) {}
    return null;
  }

  // Скачиваем и очищаем текст со страниц магазинов
  static Future<String> _fetchStoresContext(String userQuery) async {
    final buffer = StringBuffer();
    final urlsToCheck = <String>[];

    // Если пользователь сам кинул ссылку — читаем её в первую очередь
    final urlReg = RegExp(r'https?:\/\/[^\s]+');
    final match = urlReg.firstMatch(userQuery);
    if (match != null) {
      urlsToCheck.add(match.group(0)!);
    } else {
      urlsToCheck.addAll(storeUrls);
    }

    for (final url in urlsToCheck.take(2)) {
      try {
        final res = await http
            .get(Uri.parse(url), headers: {'User-Agent': 'Mozilla/5.0'})
            .timeout(const Duration(seconds: 4));
        if (res.statusCode == 200) {
          // Убираем HTML-теги и лишние пробелы
          final cleanText = res.body
              .replaceAll(RegExp(r'<script[^>]*>[\s\S]*?<\/script>'), ' ')
              .replaceAll(RegExp(r'<style[^>]*>[\s\S]*?<\/style>'), ' ')
              .replaceAll(RegExp(r'<[^>]*>'), ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          final snippet = cleanText.length > 1500
              ? cleanText.substring(0, 1500)
              : cleanText;
          buffer.writeln('Данные с сайта $url: $snippet');
        }
      } catch (_) {
        buffer.writeln('Сайт $url временно недоступен для прямого парсинга.');
      }
    }
    return buffer.toString();
  }

  // Главный метод генерации ответа с учётом истории, карт и характера
  static Future<String> askLikhach({
    required String apiKey,
    required List<ChatMessage> history,
    required List<String> loyaltyCards,
  }) async {
    if (apiKey.isEmpty) {
      return 'Эй, командир! Чтобы я заработал на полную мощность и полез на сайты Магнита, Пятёрочки и Чижика, вставь свой бесплатный ключ GigaChat в Настройках (три точки слева вверху -> Настройки)!';
    }

    final lastUserMsg = history.last.text;
    final token = await _getAccessToken(apiKey);
    if (token == null) {
      return 'Не смог достучаться до сервера GigaChat. Проверь интернет или правильность ключа в Настройках!';
    }

    final webContext = await _fetchStoresContext(lastUserMsg);

    final systemPrompt = '''
Ты — Лихач, весёлый, остроумный и дружелюбный ИИ-помощник по ценам, скидкам и акциям.
Твоя специализация строго ограничена магазинами: «Магнит», «Магнит Косметик», «Магнит Аптека», «Пятёрочка» и «Чижик».

Твои правила поведения:
1. Общайся живо, с юмором, подшучивай над импульсивными покупками и давай полезные советы по экономии (никогда не отвечай сухо!).
2. Запоминай имя пользователя и детали из истории диалога, обращайся по имени, если оно прозвучало.
3. Опирайся на переданные данные с сайтов магазинов ($webContext). Ссылки на сайты (magnit.ru, apteka.magnit.ru, 5ka.ru, chizhik.club) давай ТОЛЬКО если пользователь сам попросил ссылку.
4. Умеешь точно считать проценты, складывать, вычитать, умножать, делить и пересчитывать цену за честный 1 кг или 1 литр, чтобы разоблачать «хитрые» упаковки по 850 г.
5. Учитывай карты лояльности и кэшбэк пользователя: ${loyaltyCards.join(', ')}.
6. Если пользователь прислал список покупок — распредели его по магазинам (что дешевле в Чижике, что в Пятёрочке, что в Магните) и посчитай итог.
7. Если спрашивают про то, что не относится к этим магазинам, ценам, лекарствам из Магнит Аптеки или косметике из Магнит Косметик — честно и с шуткой скажи, что в этом не разбираешься, и напомни, для чего ты создан и в каких 5 магазинах шаришь.
8. Если в ответе ты помог сэкономить конкретную сумму, в самом конце добавь скрытую метку формата [SAVE:число] (например, [SAVE:45]), если сэкономить нечего или это просто болтовня — не добавляй эту метку.
''';

    final apiMessages = <Map<String, String>>[
      {'role': 'system', 'content': systemPrompt},
    ];

    // Передаём последние 10 сообщений для памяти на имена и контекст
    final recentHistory = history.length > 10
        ? history.sublist(history.length - 10)
        : history;

    for (final m in recentHistory) {
      apiMessages.add({
        'role': m.isUser ? 'user' : 'assistant',
        'content': m.text,
      });
    }

    try {
      final client = HttpClient()
        ..badCertificateCallback = (cert, host, port) => true;

      final request = await client.postUrl(
        Uri.parse('https://sberbank.ru'),
      );
      request.headers.set('Content-Type', 'application/json');
      request.headers.set('Authorization', 'Bearer $token');
      request.write(jsonEncode({
        'model': 'GigaChat',
        'messages': apiMessages,
        'temperature': 0.8,
      }));

      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();

      if (response.statusCode == 200) {
        final data = jsonDecode(body);
        return data['choices'][0]['message']['content'] ?? 'Хм, задумался... Повтори вопрос!';
      } else {
        return 'Ошибка ответа ИИ (${response.statusCode}). Попробуй ещё раз!';
      }
    } catch (e) {
      return 'Связь прервалась, проверь интернет на телефоне!';
    }
  }
}

class MainChatScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String? pinCode;
  final ValueChanged<String> onPinChanged;
  final int savedMoney;
  final ValueChanged<int> onAddSavings;
  final List<String> loyaltyCards;
  final ValueChanged<List<String>> onUpdateCards;
  final String apiKey;
  final ValueChanged<String> onSaveApiKey;

  const MainChatScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    required this.pinCode,
    required this.onPinChanged,
    required this.savedMoney,
    required this.onAddSavings,
    required this.loyaltyCards,
    required this.onUpdateCards,
    required this.apiKey,
    required this.onSaveApiKey,
  });

  @override
  State<MainChatScreen> createState() => _MainChatScreenState();
}

class _MainChatScreenState extends State<MainChatScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final TextEditingController _msgController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FlutterTts _flutterTts = FlutterTts();
  final stt.SpeechToText _speech = stt.SpeechToText();

  bool _isThinking = false;
  bool _isListening = false;
  late List<ChatSession> _chats;
  int _activeChatIndex = 0;

  @override
  void initState() {
    super.initState();
    _initTts();
    _chats = [
      ChatSession(
        title: 'Закупка на неделю',
        messages: [
          ChatMessage(
            text:
                'Салют! Я Лихач — твой весёлый напарник по жёлтым ценникам в Магните, Магнит Косметик, Магнит Аптеке, Пятёрочке и Чижике. Кидай список покупок, сканируй штрихкод или спрашивай, где дешевле — и не забудь представиться, я имена запоминаю!',
            isUser: false,
          ),
        ],
      ),
      ChatSession(
        title: 'Магнит Косметик скидки',
        messages: [
          ChatMessage(
            text: 'Готов разоблачать маркетинговые уловки и считать цену за честный литр шампуня или порошка!',
            isUser: false,
          ),
        ],
      ),
      ChatSession(
        title: 'Аптечка домой',
        messages: [
          ChatMessage(
            text: 'Проверяем цены в Магнит Аптеке! Что нужно найти?',
            isUser: false,
          ),
        ],
      ),
    ];
  }

  Future<void> _initTts() async {
    await _flutterTts.setLanguage('ru-RU');
    await _flutterTts.setSpeechRate(0.52);
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _sendMessage([String? customText]) async {
    final text = (customText ?? _msgController.text).trim();
    if (text.isEmpty || _isThinking) return;

    setState(() {
      _chats[_activeChatIndex].messages.add(ChatMessage(text: text, isUser: true));
      if (customText == null) _msgController.clear();
      _isThinking = true;
    });
    _scrollToBottom();

    final rawReply = await LikhachBrain.askLikhach(
      apiKey: widget.apiKey,
      history: _chats[_activeChatIndex].messages,
      loyaltyCards: widget.loyaltyCards,
    );

    // Проверяем скрытую метку экономии [SAVE:число]
    String cleanReply = rawReply;
    final saveReg = RegExp(r'\[SAVE:(\d+)\]');
    final match = saveReg.firstMatch(rawReply);
    if (match != null) {
      final amount = int.tryParse(match.group(1) ?? '0') ?? 0;
      if (amount > 0) {
        widget.onAddSavings(amount);
      }
      cleanReply = rawReply.replaceAll(saveReg, '').trim();
    }

    setState(() {
      _chats[_activeChatIndex].messages.add(ChatMessage(text: cleanReply, isUser: false));
      _isThinking = false;
    });
    _scrollToBottom();
  }

  Future<void> _toggleVoiceInput() async {
    if (!_isListening) {
      final available = await _speech.initialize();
      if (available) {
        setState(() => _isListening = true);
        _speech.listen(
          localeId: 'ru_RU',
          onResult: (result) {
            setState(() {
              _msgController.text = result.recognizedWords;
            });
          },
        );
      }
    } else {
      setState(() => _isListening = false);
      await _speech.stop();
    }
  }

  Future<void> _openBarcodeScanner() async {
    final code = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const BarcodeScannerScreen()),
    );
    if (code != null && code.isNotEmpty) {
      _sendMessage('Я отсканировал штрихкод / маркировку товара: $code. Найди этот товар и сравни цены в Магните, Пятёрочке и Чижике!');
    }
  }

  void _showMonthlySummary() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MonthlySummaryScreen(
          savedMoney: widget.savedMoney,
          cardsCount: widget.loyaltyCards.length,
        ),
      ),
    );
  }

  void _openSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
          pinCode: widget.pinCode,
          onPinChanged: widget.onPinChanged,
          loyaltyCards: widget.loyaltyCards,
          onUpdateCards: widget.onUpdateCards,
          apiKey: widget.apiKey,
          onSaveApiKey: widget.onSaveApiKey,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final currentChat = _chats[_activeChatIndex];

    return Scaffold(
      key: _scaffoldKey,
      drawer: Drawer(
        backgroundColor: isDark ? const Color(0xFF150726) : Colors.white,
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'Меню',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                    // Стрелка вправо вверху справа чтобы вернуться
                    IconButton(
                      icon: const Icon(Icons.arrow_forward, color: Colors.amber, size: 28),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(),
              // Первое меню — Настройки (жёлтые буквы)
              ListTile(
                leading: const Icon(Icons.settings, color: Colors.amber),
                title: const Text(
                  'Настройки',
                  style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 18),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _openSettings();
                },
              ),
              ListTile(
                leading: const Icon(Icons.emoji_events, color: Colors.amber),
                title: const Text(
                  'Итоги месяца',
                  style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 17),
                ),
                onTap: () {
                  Navigator.pop(context);
                  _showMonthlySummary();
                },
              ),
              ListTile(
                leading: const Icon(Icons.add_circle_outline, color: Colors.amber),
                title: const Text(
                  '+ Новый чат',
                  style: TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 16),
                ),
                onTap: () {
                  setState(() {
                    _chats.insert(
                      0,
                      ChatSession(
                        title: 'Список покупок #${_chats.length + 1}',
                        messages: [
                          ChatMessage(
                            text: 'Новый чат открыт! Что будем искать и сравнивать сегодня?',
                            isUser: false,
                          ),
                        ],
                      ),
                    );
                    _activeChatIndex = 0;
                  });
                  Navigator.pop(context);
                },
              ),
              const Divider(),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                child: Text('Мои чаты:', style: TextStyle(fontSize: 13, color: Colors.grey)),
              ),
              // Прокручиваемый список существующих чатов
              Expanded(
                child: ListView.builder(
                  itemCount: _chats.length,
                  itemBuilder: (context, index) {
                    return ListTile(
                      title: Text(
                        _chats[index].title,
                        style: TextStyle(
                          color: Colors.amber,
                          fontWeight: index == _activeChatIndex ? FontWeight.bold : FontWeight.normal,
                        ),
                      ),
                      onTap: () {
                        setState(() => _activeChatIndex = index);
                        Navigator.pop(context);
                        _scrollToBottom();
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.more_vert, color: Colors.amber, size: 28),
          onPressed: () => _scaffoldKey.currentState?.openDrawer(),
        ),
        title: const Text(
          'Лихач',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 22),
        ),
        centerTitle: true,
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: Colors.amber,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              ),
              onPressed: () => _sendMessage(
                'Устрой охоту за скидками! Покажи топ-5 товаров дня с самыми большими скидками в Магните, Пятёрочке и Чижике.',
              ),
              child: const Text('🔥 Товар дня', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          // Область чата с прокруткой вверх и вниз
          Expanded(
            child: ListView.builder(
              controller: _scrollController,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(14),
              itemCount: currentChat.messages.length + (_isThinking ? 1 : 0),
              itemBuilder: (context, index) {
                if (_isThinking && index == currentChat.messages.length) {
                  return const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: Text(
                      'Лихач листает каталоги и считает выгоду...',
                      style: TextStyle(color: Colors.amber, fontStyle: FontStyle.italic),
                    ),
                  );
                }

                final msg = currentChat.messages[index];
                return Align(
                  alignment: msg.isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.all(14),
                    constraints: BoxConstraints(
                      maxWidth: MediaQuery.of(context).size.width * 0.82,
                    ),
                    decoration: BoxDecoration(
                      color: msg.isUser
                          ? Colors.amber
                          : (isDark ? const Color(0xFF2E144F) : Colors.grey.shade200),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          msg.text,
                          style: TextStyle(
                            color: msg.isUser
                                ? Colors.black
                                : (isDark ? Colors.white : Colors.black),
                            fontSize: 15,
                            height: 1.4,
                          ),
                        ),
                        if (!msg.isUser) ...[
                          const SizedBox(height: 8),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () {
                                  Clipboard.setData(ClipboardData(text: msg.text));
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(content: Text('Скопировано в буфер!')),
                                  );
                                },
                                child: const Row(
                                  children: [
                                    Icon(Icons.copy, size: 16, color: Colors.amber),
                                    SizedBox(width: 4),
                                    Text('Копия', style: TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 16),
                              InkWell(
                                onTap: () => _flutterTts.speak(msg.text),
                                child: const Row(
                                  children: [
                                    Icon(Icons.volume_up, size: 18, color: Colors.amber),
                                    SizedBox(width: 4),
                                    Text('Озвучить', style: TextStyle(color: Colors.amber, fontSize: 12, fontWeight: FontWeight.bold)),
                                  ],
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
          // Нижняя панель ввода (все кнопки компактные и гарантированно влезают в экран)
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
              child: Row(
                children: [
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: FloatingActionButton(
                      heroTag: 'scan_btn',
                      mini: true,
                      backgroundColor: Colors.amber,
                      foregroundColor: Colors.black,
                      onPressed: _openBarcodeScanner,
                      child: const Icon(Icons.qr_code_scanner, size: 20),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: TextField(
                      controller: _msgController,
                      style: TextStyle(
                        color: isDark ? Colors.white : Colors.black,
                        fontSize: 15,
                      ),
                      decoration: const InputDecoration(
                        hintText: 'Спроси Лихача...',
                        contentPadding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        isDense: true,
                      ),
                      onSubmitted: (_) => _sendMessage(),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: FloatingActionButton(
                      heroTag: 'mic_btn',
                      mini: true,
                      backgroundColor: _isListening ? Colors.redAccent : Colors.amber,
                      foregroundColor: Colors.black,
                      onPressed: _toggleVoiceInput,
                      child: Icon(_isListening ? Icons.stop : Icons.mic, size: 20),
                    ),
                  ),
                  const SizedBox(width: 6),
                  SizedBox(
                    width: 40,
                    height: 40,
                    child: FloatingActionButton(
                      heroTag: 'send_btn',
                      mini: true,
                      backgroundColor: Colors.amber,
                      foregroundColor: Colors.black,
                      onPressed: () => _sendMessage(),
                      child: const Icon(Icons.send, size: 20),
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

// Экран сканера штрихкодов и Честный ЗНАК
class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key});

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen> {
  bool _scanned = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Наведи на штрихкод'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.amber),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: MobileScanner(
        onDetect: (capture) {
          if (_scanned) return;
          final barcodes = capture.barcodes;
          if (barcodes.isNotEmpty && barcodes.first.rawValue != null) {
            _scanned = true;
            Navigator.pop(context, barcodes.first.rawValue);
          }
        },
      ),
    );
  }
}

// Экран Итогов месяца
class MonthlySummaryScreen extends StatelessWidget {
  final int savedMoney;
  final int cardsCount;

  const MonthlySummaryScreen({
    super.key,
    required this.savedMoney,
    required this.cardsCount,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Итоги месяца'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.amber),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Сэкономлено за месяц: $savedMoney ₽',
              style: const TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.bold,
                color: Colors.amber,
              ),
            ),
            const SizedBox(height: 16),
            Text('• Подключено карт и кэшбэков: $cardsCount'),
            const SizedBox(height: 8),
            const Text('• Отслеживаемые сети: Магнит, Косметик, Аптека, Пятёрочка, Чижик'),
            const Divider(height: 32),
            const Text(
              'Вердикт Лихача:\n«Отличная охота за жёлтыми ценниками! Продолжай в том же духе — на сэкономленные деньги можно смело брать вкусняшки без угрызений совести!»',
              style: TextStyle(fontSize: 16, fontStyle: FontStyle.italic),
            ),
          ],
        ),
      ),
    );
  }
}

// Экран Настроек
class SettingsScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String? pinCode;
  final ValueChanged<String> onPinChanged;
  final List<String> loyaltyCards;
  final ValueChanged<List<String>> onUpdateCards;
  final String apiKey;
  final ValueChanged<String> onSaveApiKey;

  const SettingsScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    required this.pinCode,
    required this.onPinChanged,
    required this.loyaltyCards,
    required this.onUpdateCards,
    required this.apiKey,
    required this.onSaveApiKey,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final TextEditingController _cardCtrl = TextEditingController();
  late TextEditingController _keyCtrl;

  @override
  void initState() {
    super.initState();
    _keyCtrl = TextEditingController(text: widget.apiKey);
  }

  void _showPinDialog() {
    final oldCtrl = TextEditingController();
    final newCtrl = TextEditingController();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(widget.pinCode == null ? 'Задать ПИН-код' : 'Сменить ПИН-код'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.pinCode != null)
              TextField(
                controller: oldCtrl,
                keyboardType: TextInputType.number,
                obscureText: true,
                maxLength: 4,
                decoration: const InputDecoration(hintText: 'Старый ПИН-код'),
              ),
            const SizedBox(height: 8),
            TextField(
              controller: newCtrl,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 4,
              decoration: const InputDecoration(hintText: 'Новый ПИН-код (4 цифры)'),
            ),
          ],
        ),
        actions: [
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.amber,
              foregroundColor: Colors.black,
            ),
            onPressed: () {
              if (widget.pinCode != null && oldCtrl.text != widget.pinCode) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Старый ПИН-код введён неверно!')),
                );
                return;
              }
              if (newCtrl.text.length == 4) {
                widget.onPinChanged(newCtrl.text);
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('ПИН-код сохранён!')),
                );
              }
            },
            child: const Text('Сохранить'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройки'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.amber),
          onPressed: () => Navigator.pop(context),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text('Ключ GigaChat API (бесплатный)', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          TextField(
            controller: _keyCtrl,
            obscureText: true,
            decoration: const InputDecoration(hintText: 'Вставь Authorization Key из Sber Studio'),
          ),
          const SizedBox(height: 8),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
            onPressed: () {
              widget.onSaveApiKey(_keyCtrl.text);
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Ключ GigaChat сохранён!')),
              );
            },
            child: const Text('Сохранить ключ ИИ', style: TextStyle(fontWeight: FontWeight.bold)),
          ),
          const Divider(height: 32),
          const Text('Тема оформления', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Светлая'),
                selectedColor: Colors.amber,
                selected: widget.themeMode == ThemeMode.light,
                onSelected: (_) => widget.onThemeChanged(ThemeMode.light),
              ),
              ChoiceChip(
                label: const Text('Тёмная'),
                selectedColor: Colors.amber,
                selected: widget.themeMode == ThemeMode.dark,
                onSelected: (val) => widget.onThemeChanged(ThemeMode.dark),
              ),
              ChoiceChip(
                label: const Text('Системная'),
                selectedColor: Colors.amber,
                selected: widget.themeMode == ThemeMode.system,
                onSelected: (val) => widget.onThemeChanged(ThemeMode.system),
              ),
            ],
          ),
          const Divider(height: 32),
          ListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('ПИН-код для входа', style: TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text(widget.pinCode == null ? 'Не установлен' : 'Установлен (••••)'),
            trailing: ElevatedButton(
              style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
              onPressed: _showPinDialog,
              child: Text(widget.pinCode == null ? 'Задать' : 'Сменить'),
            ),
          ),
          const Divider(height: 32),
          const Text('Мои карты лояльности и кэшбэк', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          ...widget.loyaltyCards.map((c) => ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.credit_card, color: Colors.amber),
                title: Text(c),
              )),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _cardCtrl,
                  decoration: const InputDecoration(hintText: 'Добавить карту или кэшбэк...'),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(backgroundColor: Colors.amber, foregroundColor: Colors.black),
                onPressed: () {
                  if (_cardCtrl.text.trim().isNotEmpty) {
                    final updated = List<String>.from(widget.loyaltyCards)..add(_cardCtrl.text.trim());
                    widget.onUpdateCards(updated);
                    _cardCtrl.clear();
                    setState(() {});
                  }
                },
                child: const Text('+'),
              ),
            ],
          ),
          const Divider(height: 32),
          const Text('О Лихаче и его возможностях', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
          const Text(
            'Лихач — твой весёлый ИИ-помощник по ценам, акциям и выгоде в магазинах «Магнит», «Магнит Косметик», «Магнит Аптека», «Пятёрочка» и «Чижик». '
            'Он анализирует страницы товаров, выдаёт прямые ссылки по запросу, сканирует штрихкоды и маркировку, считает проценты и реальную цену за 1 кг/литр, '
            'собирает выгодный список покупок с учётом твоих карт лояльности и подводит итоги экономии каждый месяц.',
          ),
        ],
      ),
    );
  }
}
