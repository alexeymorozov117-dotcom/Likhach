import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:speech_to_text/speech_to_text.dart' as stt;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:url_launcher/url_launcher.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const LikhachApp());
}

class LikhachReply {
  final String text;
  final String? productQuery;
  final bool showLinkButton;
  LikhachReply({required this.text, this.productQuery, this.showLinkButton = false});
}

// ======================= ЖИВЫЕ ОНЛАЙН-МОЗГИ ЛИХАЧА =======================
class LikhachBrain {
  static final _rnd = Random();

  // Подбор 2-3 живых статусов под тему запроса
  static List<String> buildThinkingSteps(String query) {
    final low = query.toLowerCase();
    final general = [
      'Ищу товар...',
      'Везу тележку...',
      'Подхожу к нужной полке...',
      'Вижу их...',
      'Включаю радар жёлтых ценников...',
      'Отгоняю маркетологов от ценника...',
      'Читаю отзывы покупателей...',
      'Ищу выгоду...',
      'Почти нашёл...',
      'Несу самую сочную цену...',
      'Считаю цену за килограмм...',
      'Прицеливаюсь к скидке...',
      'Заглядываю на нижнюю полку...',
      'Проверяю, не халтурят ли с весом...',
      'Заглядываю за угол стеллажа...',
      'Достаю калькулятор выгоды...',
      'Прищуриваюсь на мелкий шрифт...',
      'Ищу, где спрятали акцию...',
      'Проверяю утренний завоз...',
      'Обхожу хитрые уловки ценников...',
      'Сравниваю два соседних ряда...',
      'Пробиваю цену по штрихкоду...',
      'Хватаю лучший вариант с полки...',
    ];

    final specific = <String>[];
    if (RegExp(r'(таблет|лекарств|витамин|аптек|сироп|мазь|бинт|пластыр|от головы|от кашля|температур)').hasMatch(low)) {
      specific.addAll([
        'Заглядываю в Магнит Аптеку...',
        'Сверяю цены в аптечных каталогах...',
        'Сверяю сроки годности...',
      ]);
    } else if (RegExp(r'(шампун|мыло|крем|гель|порошок|косметик|помад|тушь|дезодорант|зубн|памперс|салфет|бумаг|средство)').hasMatch(low)) {
      specific.addAll([
        'Заглядываю в Магнит Косметик...',
        'Проверяю полки в Чижике...',
        'Ищу скидки в Пятёрочке...',
      ]);
    } else {
      specific.addAll([
        'Заглядываю в Чижик...',
        'Листаю каталог Пятёрочки...',
        'Проверяю акции в Магните...',
        'Пробираюсь мимо сладкого отдела...',
        'Сверяю сроки годности...',
      ]);
    }

    general.shuffle(_rnd);
    specific.shuffle(_rnd);

    return [
      general[0],
      specific[0],
      general[1],
    ];
  }

  static Future<LikhachReply> ask({
    required String prompt,
    required List<String> cards,
    required bool isInformal,
    required ValueChanged<bool> onModeChanged,
    required List<Map<String, String>> history,
    String? lastProductQuery,
  }) async {
    final clean = prompt.trim();
    final low = clean.toLowerCase();

    // 1. Разрешение перейти на «ты» или возврат на «Вы»
    if (RegExp(r'(на ты|можешь на ты|давай на ты|обращайся на ты|перейди на ты)').hasMatch(low)) {
      onModeChanged(true);
      return LikhachReply(
        text: 'Договорились, переходим на «ты»! Теперь мы с тобой в одной команде охотников за жёлтыми ценниками. Что будем проверять в первую очередь?',
      );
    }
    if (RegExp(r'(на вы|обращайтесь на вы|давайте на вы|перейдите на вы)').hasMatch(low)) {
      onModeChanged(false);
      return LikhachReply(
        text: 'Принято! Снова обращаюсь к Вам исключительно на «Вы» и с полным уважением к Вашему кошельку. Какой товар проверим?',
      );
    }

    // 2. Согласие открыть ссылку после вопроса Лихача
    if (lastProductQuery != null &&
        RegExp(r'^(да|давай|конечно|хочу|скинь|дай|покажи|ссылку|давай ссылку|скинь ссылку|ок|ага|угу|можно)[!?. ]*$').hasMatch(low)) {
      return LikhachReply(
        text: isInformal
            ? 'Держи! Нажимай на яркую кнопку прямо под моим сообщением — открою страницу с «$lastProductQuery» в твоём браузере!'
            : 'Пожалуйста! Нажмите на яркую кнопку прямо под моим сообщением — откроется страница с «$lastProductQuery» в Вашем браузере!',
        productQuery: lastProductQuery,
        showLinkButton: true,
      );
    }

    // 3. Проверка штрихкода
    final barcodeMatch = RegExp(r'\b(\d{8}|\d{12,14})\b').firstMatch(clean);
    if (barcodeMatch != null) {
      return await _handleBarcode(barcodeMatch.group(1)!, cards, isInformal);
    }

    // 4. Калькулятор честной цены за кг/л
    final unitCalc = _tryCalculateUnitPrice(clean, isInformal);
    if (unitCalc != null) {
      return LikhachReply(text: unitCalc);
    }

    // 5. Живой поиск цен/отзывов + уникальная генерация ответа
    return await _generateLiveResponse(clean, cards, isInformal, history);
  }
    static String? _tryCalculateUnitPrice(String text, bool isInformal) {
    final low = text.toLowerCase();
    final pairRegex = RegExp(r'(\d+(?:[.,]\d+)?)\s*(г|гр|кг|мл|л|шт)\b[^0-9]{0,15}(\d+(?:[.,]\d+)?)\s*(?:р|руб|₽)?');
    final matches = pairRegex.allMatches(low).toList();
    if (matches.isEmpty) return null;

    final buf = StringBuffer('🧮 Считаю по-честному, без маркетинговых фокусов!\n\n');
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
      } else if (unit == 'мл') {
        normQty = qty / 1000.0;
        baseLabel = '1 л';
      } else if (unit == 'л') {
        baseLabel = '1 л';
      } else if (unit == 'шт') {
        baseLabel = '1 шт.';
      }

      if (normQty <= 0) continue;
      final perBase = price / normQty;
      buf.writeln('Вариант ${i + 1}: за $qty $unit просят $price ₽ — выходит примерно ${perBase.toStringAsFixed(0)} ₽ за $baseLabel.');

      if (bestUnit == null || perBase < bestUnit) {
        bestUnit = perBase;
        bestIndex = i + 1;
      }
    }

    if (matches.length > 1 && bestUnit != null) {
      buf.writeln(isInformal
          ? '\n🏆 Короче, бери Вариант $bestIndex — он реально выгоднее (${bestUnit.toStringAsFixed(0)} ₽ за полную меру). Не давай себя обхитрить!'
          : '\n🏆 Советую взять Вариант $bestIndex — он ощутимо выгоднее (${bestUnit.toStringAsFixed(0)} ₽ за полную меру). Так Вы точно не переплатите!');
    } else if (bestUnit != null) {
      buf.writeln(isInformal
          ? '\n💡 Запомни эту цифру (${bestUnit.toStringAsFixed(0)} ₽) и сравни с ценником на соседней полке!'
          : '\n💡 Запомните эту цифру (${bestUnit.toStringAsFixed(0)} ₽) — по ней легко понять, честная ли скидка на соседней полке!');
    }
    return buf.toString();
  }

  static Future<LikhachReply> _handleBarcode(String code, List<String> cards, bool isInformal) async {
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

    final target = productName.isNotEmpty
        ? (brand.isNotEmpty ? '$productName ($brand)' : productName)
        : code;

    final reply = await _generateLiveResponse(
      productName.isNotEmpty ? 'Расскажи про товар: $target' : 'Штрихкод $code',
      cards,
      isInformal,
      [],
      forcedProduct: target,
    );

    final prefix = productName.isNotEmpty
        ? '📦 По штрихкоду $code я сразу узнал этот товар — это «$target»!\n\n'
        : '🔍 Штрихкод $code в открытой базе пока прячется, но я пробежался по магазинам:\n\n';

    return LikhachReply(
      text: '$prefix${reply.text}',
      productQuery: target,
      showLinkButton: false,
    );
  }

  static Future<LikhachReply> _generateLiveResponse(
    String userText,
    List<String> cards,
    bool isInformal,
    List<Map<String, String>> history, {
    String? forcedProduct,
  }) async {
    final cleanQuery = (forcedProduct ?? userText)
        .replaceAll(RegExp(r'(сколько стоит|почем|почём|найди|скидки на|акции на|цена на|где дешевле|отзывы на|отзывы о|расскажи про|что скажешь про)', caseSensitive: false), '')
        .trim();
    final target = cleanQuery.isEmpty ? userText : cleanQuery;

    final isSimpleGreeting = RegExp(r'^(привет|здравствуй|здравствуйте|хай|салют|ку|добрый день|добрый вечер|доброе утро|как дела|ты кто|кто вы|что умеешь)[!?. ]*$', caseSensitive: false).hasMatch(userText);

    // 1. Собираем свежие цены и отзывы из интернета, если речь о товаре
    final rawNotes = <String>[];
    final foundPrices = <double>[];

    if (!isSimpleGreeting) {
      try {
        final searchUrl = Uri.parse('https://duckduckgo.com{Uri.encodeComponent("$target цена отзывы акция магнит пятерочка чижик руб")}');
        final res = await http.get(searchUrl, headers: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36',
        }).timeout(const Duration(seconds: 7));

        if (res.statusCode == 200) {
          final snippetMatches = RegExp(r'class="result__snippet"[^>]*>(.*?)<\/a>', dotAll: true).allMatches(res.body);
          for (final m in snippetMatches.take(5)) {
            final txt = m.group(1)!
                .replaceAll(RegExp(r'<[^>]*>'), ' ')
                .replaceAll('&quot;', '"')
                .replaceAll('&amp;', '&')
                .replaceAll('&#x27;', "'")
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            if (txt.length > 15) {
              rawNotes.add(txt);
              for (final pm in RegExp(r'(\d{2,5}(?:[.,]\d{1,2})?)\s*(?:₽|руб\.?)').allMatches(txt)) {
                final val = double.tryParse(pm.group(1)!.replaceAll(',', '.'));
                if (val != null && val >= 10 && val <= 50000) {
                  foundPrices.add(val);
                }
              }
            }
          }
        }
      } catch (_) {}
    }

    // 2. Пробуем живую генерацию через бесплатный облачный ИИ-шлюз без ключей
    final styleRule = isInformal
        ? 'Обращайся к собеседнику на «ты», дружелюбно, просто и весело.'
        : 'Обращайся к собеседнику строго на «Вы», вежливо, простыми словами и с лёгким юмором.';

    final cardsInfo = cards.isNotEmpty ? 'У пользователя есть карты лояльности: ${cards.join(", ")}.' : '';
    final factsInfo = rawNotes.isNotEmpty
        ? 'Свежие данные из магазинов и отзывов по запросу: ${rawNotes.join(" | ")}'
        : '';

    final systemPrompt = '''
Ты — Лихач, весёлый и живой ИИ-помощник по ценам, акциям и отзывам на товары в сетях Магнит, Магнит Косметик, Магнит Аптека, Пятёрочка и Чижик.
Правила:
1. $styleRule
2. Говори максимально простыми, человеческими словами, без сложных терминов, без канцелярита и без шаблонных списков. Каждый раз формулируй ответ по-новому.
3. Понимай любые слова, сленг и вопросы. Если спрашивают не про покупки (погода, уроки, игры и т.д.) — весело отшутись и верни разговор к скидкам и товарам.
4. НИКОГДА не вставляй в ответ ссылки (ни http, ни сайты).
5. Если разговор о конкретном товаре — перескажи своими словами цены, где выгоднее искать и какие отзывы пишут покупатели, $cardsInfo и в самом конце обязательно спроси ровно так: «Может, дать ссылку на этот товар?»
$factsInfo
''';

    try {
      final messages = <Map<String, String>>[
        {'role': 'system', 'content': systemPrompt},
        ...history.take(4),
        {'role': 'user', 'content': userText},
      ];

      final aiRes = await http
          .post(
            Uri.parse('https://pollinations.ai'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'messages': messages,
              'model': 'openai',
              'seed': _rnd.nextInt(999999),
            }),
          )
          .timeout(const Duration(seconds: 9));

      if (aiRes.statusCode == 200 && aiRes.body.trim().isNotEmpty) {
        var generated = utf8.decode(aiRes.bodyBytes).trim();
        // Убираем случайные ссылки, если нейросеть вдруг их вставила
        generated = generated.replaceAll(RegExp(r'https?:\/\/\S+'), '').trim();
        final asksLink = generated.toLowerCase().contains('ссылку на этот товар');

        return LikhachReply(
          text: generated,
          productQuery: (!isSimpleGreeting && asksLink) ? target : null,
          showLinkButton: false,
        );
      }
    } catch (_) {}

    // 3. Встроенный резервный генератор (если облако на секунду недоступно)
    return _fallbackStoryGenerator(target, rawNotes, foundPrices, cards, isInformal, isSimpleGreeting);
  }

  static LikhachReply _fallbackStoryGenerator(
    String target,
    List<String> rawNotes,
    List<double> foundPrices,
    List<String> cards,
    bool isInformal,
    bool isSimpleGreeting,
  ) {
    if (isSimpleGreeting) {
      final greets = isInformal
          ? [
              'Привет-привет! Лихач уже на низком старте! Напиши любой товар или кидай штрихкод — сбегаю по полкам и всё расскажу простыми словами!',
              'Салют! Рад тебя видеть! Какой товар сегодня проверим на честную цену и отзывы покупателей?',
            ]
          : [
              'Здравствуйте! Лихач на связи! Назовите любой товар — я пробегусь по ценам и отзывам и всё весело перескажу!',
              'Доброго дня! Готов помочь Вам сэкономить. Какой товар сегодня проверим в Магните, Пятёрочке или Чижике?',
            ];
      return LikhachReply(text: greets[_rnd.nextInt(greets.length)]);
    }

    final allText = rawNotes.join(' ').toLowerCase();
    final goodReviews = allText.contains('вкусн') || allText.contains('хорош') || allText.contains('отличн') || allText.contains('рекоменд');
    final badReviews = allText.contains('плох') || allText.contains('ужас') || allText.contains('невкусн') || allText.contains('дорого');

    final buf = StringBuffer();
    if (foundPrices.isNotEmpty) {
      foundPrices.sort();
      final minP = foundPrices.first.toStringAsFixed(0);
      final maxP = foundPrices.last.toStringAsFixed(0);
      buf.writeln(minP == maxP
          ? 'Заглянул я в свежие каталоги по поводу «$target» — сейчас этот товар чаще всего отдают примерно за $minP ₽.'
          : 'Пробежался я по свежим ценникам на «$target»! По акции его сейчас можно поймать примерно за $minP ₽, а без скидки просят до $maxP ₽.');
    } else {
      buf.writeln('Проверил я полки насчёт «$target» — за самой скромной ценой лучше заглянуть в Чижик, а в Магните и Пятёрочке выгодно ловить по жёлтым ценникам.');
    }

    if (goodReviews && !badReviews) {
      buf.writeln('По отзывам покупателей всё бодро: люди хвалят качество и пишут, что за эти деньги брать точно стоит!');
    } else if (badReviews && !goodReviews) {
      buf.writeln('А вот отзывы покупателей настораживают: народ ворчит на качество и советует без большой скидки не брать.');
    } else {
      buf.writeln('Отзывы у людей спокойные: нормальный вариант на каждый день, главное — не брать по завышенной цене без акции.');
    }

    if (cards.isNotEmpty) {
      buf.writeln(isInformal
          ? 'Не забудь на кассе свои карты (${cards.join(', ')}) — с ними выйдет ещё дешевле!'
          : 'Не забудьте показать на кассе Ваши карты (${cards.join(', ')}) — с ними цена станет ещё приятнее!');
    }

    buf.writeln('\nМожет, дать ссылку на этот товар?');
    return LikhachReply(text: buf.toString(), productQuery: target, showLinkButton: false);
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
  bool _isInformal = false;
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
    final informal = prefs.getBool('is_informal') ?? false;

    setState(() {
      _themeMode = themeStr == 'light'
          ? ThemeMode.light
          : themeStr == 'system'
              ? ThemeMode.system
              : ThemeMode.dark;
      _pinCode = (pin != null && pin.isNotEmpty) ? pin : null;
      _unlocked = _pinCode == null;
      _loyaltyCards = cards;
      _isInformal = informal;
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

  Future<void> _updateInformal(bool val) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('is_informal', val);
    setState(() => _isInformal = val);
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) {
      return const MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(body: Center(child: CircularProgressIndicator())),
      );
    }

    // Яркий насыщенный фиолетово-золотой стиль
    final darkTheme = ThemeData(
      brightness: Brightness.dark,
      scaffoldBackgroundColor: const Color(0xFF230A47),
      colorScheme: const ColorScheme.dark(
        primary: Color(0xFFFFD54F),
        secondary: Color(0xFFE040FB),
        surface: Color(0xFF3C1675),
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF311061),
        foregroundColor: Colors.white,
        elevation: 3,
      ),
    );

    final lightTheme = ThemeData(
      brightness: Brightness.light,
      scaffoldBackgroundColor: const Color(0xFFF3E5F5),
      colorScheme: const ColorScheme.light(
        primary: Color(0xFF8E24AA),
        secondary: Color(0xFFFFB300),
        surface: Colors.white,
      ),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF8E24AA),
        foregroundColor: Colors.white,
        elevation: 3,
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
              isInformal: _isInformal,
              onInformalChanged: _updateInformal,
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
              const Text('Введите ПИН-код Лихача', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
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
  final bool isInformal;
  final ValueChanged<bool> onInformalChanged;

  const MainChatScreen({
    super.key,
    required this.themeMode,
    required this.onThemeChanged,
    required this.pinCode,
    required this.onPinChanged,
    required this.loyaltyCards,
    required this.onCardsChanged,
    required this.isInformal,
    required this.onInformalChanged,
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
  String _loadingStatus = 'Ищу товар...';
  Timer? _statusTimer;
  String? _lastProductQuery;

  final FlutterTts _tts = FlutterTts();
  final stt.SpeechToText _speech = stt.SpeechToText();
  bool _isListening = false;

  @override
  void initState() {
    super.initState();
    _initTts();
    _loadChats();
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    super.dispose();
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('ru-RU');
    await _tts.setSpeechRate(0.52);
  }

  Future<void> _loadChats() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('saved_chats_v3');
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
    await prefs.setString('saved_chats_v3', jsonEncode(_chats.map((c) => c.toJson()).toList()));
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
          'text': widget.isInformal
              ? 'Привет! Я Лихач — твой личный охотник за скидками! Напиши любой товар или покажи штрихкод — всё проверю и расскажу простыми словами!'
              : 'Здравствуйте! Я Лихач — Ваш личный помощник по ценам и акциям! Назовите любой товар или отсканируйте штрихкод — я всё проверю и весело расскажу!',
        }
      ],
    );
    setState(() {
      _chats.insert(0, newChat);
      _currentIndex = 0;
      _lastProductQuery = null;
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
        content: Text('Чат «${_chats[index].title}» будет удалён.'),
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

    final steps = LikhachBrain.buildThinkingSteps(text);
    int stepIdx = 0;

    setState(() {
      _chats[_currentIndex].messages.add({'role': 'user', 'text': text});
      _isLoading = true;
      _loadingStatus = steps[0];
    });
    _saveChats();
    _scrollToBottom();

    _statusTimer?.cancel();
    _statusTimer = Timer.periodic(const Duration(milliseconds: 1100), (t) {
      if (!mounted || !_isLoading) {
        t.cancel();
        return;
      }
      if (stepIdx + 1 < steps.length) {
        stepIdx++;
        setState(() => _loadingStatus = steps[stepIdx]);
      }
    });

    final history = _chats[_currentIndex]
        .messages
        .where((m) => m['role'] == 'user' || m['role'] == 'bot')
        .map((m) => {
              'role': m['role'] == 'user' ? 'user' : 'assistant',
              'content': m['text'] ?? '',
            })
        .toList();

    final reply = await LikhachBrain.ask(
      prompt: text,
      cards: widget.loyaltyCards,
      isInformal: widget.isInformal,
      onModeChanged: widget.onInformalChanged,
      history: history,
      lastProductQuery: _lastProductQuery,
    );

    _statusTimer?.cancel();
    if (!mounted) return;

    setState(() {
      if (reply.productQuery != null) {
        _lastProductQuery = reply.productQuery;
      }
      final msgMap = <String, String>{
        'role': 'bot',
        'text': reply.text,
      };
      if (reply.showLinkButton && reply.productQuery != null) {
        msgMap['linkQuery'] = reply.productQuery!;
      }
      _chats[_currentIndex].messages.add(msgMap);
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

  Future<void> _openProductInBrowser(String query) async {
    final url = Uri.parse('https://edadeal.ru{Uri.encodeComponent(query)}');
    await launchUrl(url, mode: LaunchMode.externalApplication);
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
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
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
                const SizedBox(height: 16),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Общаться на «ты»', style: TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(widget.isInformal ? 'Сейчас Лихач на «ты»' : 'Сейчас Лихач вежливо на «Вы»'),
                  value: widget.isInformal,
                  onChanged: (v) {
                    widget.onInformalChanged(v);
                    setModalState(() {});
                  },
                ),
                const SizedBox(height: 12),
                const Text('ПИН-код на вход (оставьте пустым, чтобы отключить)', style: TextStyle(fontWeight: FontWeight.w600)),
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
                const SizedBox(height: 16),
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
                          hintText: 'Магнит, Пятёрочка, Чижик...',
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
            tooltip: 'Удалить чат',
            icon: const Icon(Icons.delete_outline, color: Color(0xFFFF8A80)),
            onPressed: currentChat == null ? null : () => _deleteChat(_currentIndex),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: TextButton.icon(
              onPressed: _openSettings,
              icon: const Icon(Icons.settings, color: Color(0xFFFFD54F)),
              label: const Text(
                'Настройки',
                style: TextStyle(color: Color(0xFFFFD54F), fontWeight: FontWeight.bold),
              ),
            ),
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
                    return ListTile(
                      selected: i == _currentIndex,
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
                            onPressed: () => _renameChat(i),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                            onPressed: () => _deleteChat(i),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.settings, color: Color(0xFFFFD54F)),
                title: const Text('Настройки', style: TextStyle(fontWeight: FontWeight.bold)),
                onTap: () {
                  Navigator.pop(context);
                  _openSettings();
                },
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
                  return Align(
                    alignment: Alignment.centerLeft,
                    child: Container(
                      margin: const EdgeInsets.symmetric(vertical: 6),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surface,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          ),
                          const SizedBox(width: 10),
                          Text(_loadingStatus, style: const TextStyle(fontStyle: FontStyle.italic)),
                        ],
                      ),
                    ),
                  );
                }
                final msg = currentChat!.messages[i];
                final isUser = msg['role'] == 'user';
                final linkQuery = msg['linkQuery'];

                return Align(
                  alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.symmetric(vertical: 6),
                    padding: const EdgeInsets.all(14),
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.85),
                    decoration: BoxDecoration(
                      color: isUser
                          ? Theme.of(context).colorScheme.primary
                          : Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(18),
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
                            height: 1.4,
                          ),
                        ),
                        if (!isUser && linkQuery != null && linkQuery.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFFFFD54F),
                              foregroundColor: Colors.black,
                            ),
                            onPressed: () => _openProductInBrowser(linkQuery),
                            icon: const Icon(Icons.open_in_browser),
                            label: Text('Открыть «$linkQuery» в магазине'),
                          ),
                        ],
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
                    onPressed: _openScanner,
                  ),
                  IconButton(
                    icon: Icon(_isListening ? Icons.mic : Icons.mic_none,
                        color: _isListening ? Colors.redAccent : null),
                    onPressed: _toggleVoice,
                  ),
                  Expanded(
                    child: TextField(
                      controller: _inputCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _sendMessage(),
                      decoration: InputDecoration(
                        hintText: 'Товар, штрихкод или вопрос...',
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

  
  
  
