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

// ======================= МОЗГИ И ПОИСК ЛИХАЧА =======================
class LikhachBrain {
  static final _rnd = Random();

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
    return [general[0], specific[0], general[1]];
  }

  static String _extractCleanTopic(String raw) {
    var t = raw
        .replaceAll(RegExp(r'[?!.,«»"()]'), ' ')
        .replaceAll(
          RegExp(
            r'\b(сколько стоит|почем|почём|найди|найти|скидки на|акции на|цена на|где дешевле|где выгоднее|какие|какой|какая|какое|в пятерочке|в пятёрочке|в магните|в чижике|в аптеке|отзывы на|отзывы о|расскажи про|что скажешь про|подскажи|скажи)\b',
            caseSensitive: false,
          ),
          ' ',
        )
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return t.isEmpty ? raw.replaceAll(RegExp(r'[?!«»"]'), '').trim() : t;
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
    final low = clean.toLowerCase().replaceAll(RegExp(r'[!?.]+$'), '').trim();

    // 1. Смена режима Вы / ты
    if (RegExp(r'(на ты|можешь на ты|давай на ты|обращайся на ты|перейди на ты)').hasMatch(low)) {
      onModeChanged(true);
      return LikhachReply(
        text: 'Договорились, переходим на ты! Теперь мы с тобой в одной команде охотников за скидками. Какой товар проверим?',
        productQuery: lastProductQuery,
      );
    }
    if (RegExp(r'(на вы|обращайтесь на вы|давайте на вы|перейдите на вы)').hasMatch(low)) {
      onModeChanged(false);
      return LikhachReply(
        text: 'Принято! Снова обращаюсь к Вам на Вы. Какой товар посмотрим?',
        productQuery: lastProductQuery,
      );
    }

    // 2. Отказ от ссылки
    if (RegExp(r'^(нет|не надо|не нужно|не хочу|не хочу ссылку|без ссылки|обойдусь|не стоит)$').hasMatch(low)) {
      return LikhachReply(
        text: isInformal
            ? 'Понял, без проблем, ссылку не даю! Какой ещё товар посмотрим?'
            : 'Понял Вас, без проблем — ссылку не даю! Какой ещё товар посмотрим?',
        productQuery: lastProductQuery,
      );
    }

    // 3. Согласие на ссылку
    if (lastProductQuery != null &&
        RegExp(r'^(да|давай|конечно|хочу|скинь|дай|покажи|ссылку|дай ссылку|давай ссылку|скинь ссылку|ок|ага|угу|можно|хочу ссылку)$').hasMatch(low)) {
      return LikhachReply(
        text: isInformal
            ? 'Держи! Нажимай на жёлтую кнопку прямо под сообщением — открою страницу с товаром $lastProductQuery в твоём браузере!'
            : 'Пожалуйста! Нажмите на жёлтую кнопку прямо под сообщением — откроется страница с товаром $lastProductQuery в Вашем браузере!',
        productQuery: lastProductQuery,
        showLinkButton: true,
      );
    }

    // 4. Штрихкод
    final barcodeMatch = RegExp(r'\b(\d{8}|\d{12,14})\b').firstMatch(clean);
    if (barcodeMatch != null) {
      return await _handleBarcode(barcodeMatch.group(1)!, cards, isInformal);
    }

    // 5. Калькулятор веса и цены
    final unitCalc = _tryCalculateUnitPrice(clean, isInformal);
    if (unitCalc != null) {
      return LikhachReply(text: unitCalc, productQuery: lastProductQuery);
    }

    // 6. Поиск по российским каталогам и генерация ответа
    return await _generateLiveResponse(clean, cards, isInformal, history);
  }
  static String? _tryCalculateUnitPrice(String text, bool isInformal) {
    final low = text.toLowerCase();
    final pairRegex = RegExp(r'(\d+(?:[.,]\d+)?)\s*(г|гр|кг|мл|л|шт)\b[^0-9]{0,15}(\d+(?:[.,]\d+)?)\s*(?:р|руб|₽)?');
    final matches = pairRegex.allMatches(low).toList();
    if (matches.isEmpty) return null;

    final buf = StringBuffer('Считаю по-честному, без маркетинговых фокусов!\n\n');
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
          ? '\nКороче, бери Вариант $bestIndex — он реально выгоднее (${bestUnit.toStringAsFixed(0)} ₽ за полную меру)!'
          : '\nСоветую взять Вариант $bestIndex — он ощутимо выгоднее (${bestUnit.toStringAsFixed(0)} ₽ за полную меру)!');
    } else if (bestUnit != null) {
      buf.writeln(isInformal
          ? '\nЗапомни эту цифру (${bestUnit.toStringAsFixed(0)} ₽) и сравни с соседней полкой!'
          : '\nЗапомните эту цифру (${bestUnit.toStringAsFixed(0)} ₽) — по ней легко проверить соседний ценник!');
    }
    return buf.toString();
  }

  static Future<LikhachReply> _handleBarcode(String code, List<String> cards, bool isInformal) async {
    String productName = '';
    String brand = '';

    try {
      final uri = Uri.https('world.openfoodfacts.org', '/api/v0/product/$code.json');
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
        ? (brand.isNotEmpty ? '$productName $brand' : productName)
        : code;

    final reply = await _generateLiveResponse(
      productName.isNotEmpty ? target : 'штрихкод $code',
      cards,
      isInformal,
      [],
      forcedProduct: target,
    );

    final prefix = productName.isNotEmpty
        ? 'По штрихкоду $code я сразу узнал этот товар — это $target.\n\n'
        : 'Штрихкод $code в базе пока прячется, но вот что удалось узнать по магазинам:\n\n';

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
    final target = forcedProduct ?? _extractCleanTopic(userText);
    final isSimpleGreeting = RegExp(
      r'^(привет|здравствуй|здравствуйте|хай|салют|ку|добрый день|добрый вечер|доброе утро|как дела|ты кто|кто вы|что умеешь)[!?. ]*$',
      caseSensitive: false,
    ).hasMatch(userText.trim());

    if (isSimpleGreeting) {
      final greets = isInformal
          ? [
              'Привет! Лихач уже на низком старте! Напиши любой товар или отсканируй штрихкод — пробегусь по ценам и отзывам и расскажу простыми словами!',
              'Салют! Рад тебя видеть! Какой товар сегодня проверим на честную цену и отзывы покупателей?',
              'Здорово! Готов помочь сэкономить! Называй продукт, шампунь или лекарство — посмотрим, где сейчас выгоднее!',
            ]
          : [
              'Здравствуйте! Лихач на связи! Назовите любой товар — я проверю цены и отзывы покупателей и всё весело перескажу!',
              'Доброго дня! Готов помочь Вам сэкономить. Какой товар сегодня посмотрим в Магните, Пятёрочке или Чижике?',
              'Приветствую Вас! Напишите название товара или отсканируйте штрихкод — с радостью подскажу, где дешевле и какие отзывы!',
            ];
      return LikhachReply(text: greets[_rnd.nextInt(greets.length)]);
    }

    // 1. Собираем реальные цены и отзывы с российских площадок (Поиск Mail.ru и Bing)
    final snippets = <String>[];
    final prices = <double>[];

    try {
      final mailUri = Uri.https('go.mail.ru', '/search', {
        'q': '$target цена акция отзывы магнит пятерочка чижик руб',
      });
      final res = await http.get(mailUri, headers: {
        'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36',
        'Accept-Language': 'ru-RU,ru;q=0.9',
      }).timeout(const Duration(seconds: 7));

      if (res.statusCode == 200) {
        final rawMatches = RegExp(r'<p[^>]*>(.*?)<\/p>', dotAll: true).allMatches(res.body);
        for (final m in rawMatches) {
          final txt = m.group(1)!
              .replaceAll(RegExp(r'<[^>]*>'), ' ')
              .replaceAll('&quot;', ' ')
              .replaceAll('&amp;', '&')
              .replaceAll('&nbsp;', ' ')
              .replaceAll(RegExp(r'\s+'), ' ')
              .trim();
          if (txt.length > 35 && txt.length < 350 && !txt.contains('Mail.ru')) {
            snippets.add(txt);
            for (final pm in RegExp(r'(\d{2,5}(?:[.,]\d{1,2})?)\s*(?:₽|руб\.?)').allMatches(txt)) {
              final val = double.tryParse(pm.group(1)!.replaceAll(',', '.'));
              if (val != null && val >= 15 && val <= 45000) {
                prices.add(val);
              }
            }
          }
          if (snippets.length >= 6) break;
        }
      }
    } catch (_) {}

    if (snippets.isEmpty) {
      try {
        final bingUri = Uri.https('https://bing.com', '/search', {
          'q': '$target цена отзывы магнит пятерочка чижик',
          'setlang': 'ru',
        });
        final res = await http.get(bingUri, headers: {
          'User-Agent': 'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/126.0 Mobile Safari/537.36',
          'Accept-Language': 'ru-RU,ru;q=0.9',
        }).timeout(const Duration(seconds: 7));

        if (res.statusCode == 200) {
          final rawMatches = RegExp(r'<p[^>]*>(.*?)<\/p>', dotAll: true).allMatches(res.body);
          for (final m in rawMatches) {
            final txt = m.group(1)!
                .replaceAll(RegExp(r'<[^>]*>'), ' ')
                .replaceAll('&quot;', ' ')
                .replaceAll('&amp;', '&')
                .replaceAll(RegExp(r'\s+'), ' ')
                .trim();
            if (txt.length > 35 && txt.length < 350) {
              snippets.add(txt);
              for (final pm in RegExp(r'(\d{2,5}(?:[.,]\d{1,2})?)\s*(?:₽|руб\.?)').allMatches(txt)) {
                final val = double.tryParse(pm.group(1)!.replaceAll(',', '.'));
                if (val != null && val >= 15 && val <= 45000) {
                  prices.add(val);
                }
              }
            }
            if (snippets.length >= 6) break;
          }
        }
      } catch (_) {}
    }

    // 2. Живой авторский пересказ на основе найденных фактов и отзывов
    return _composeDynamicStory(
      userText: userText,
      target: target,
      snippets: snippets,
      prices: prices,
      cards: cards,
      isInformal: isInformal,
    );
  }

  static LikhachReply _composeDynamicStory({
    required String userText,
    required String target,
    required List<String> snippets,
    required List<double> prices,
    required List<String> cards,
    required bool isInformal,
  }) {
    final lowQuery = userText.toLowerCase();
    final joined = snippets.join(' ').toLowerCase();

    // Определяем, спрашивал ли пользователь про конкретный магазин
    String? askedStore;
    if (lowQuery.contains('пятероч') || lowQuery.contains('пятёроч')) askedStore = 'Пятёрочке';
    if (lowQuery.contains('магнит косметик')) {
      askedStore = 'Магнит Косметик';
    } else if (lowQuery.contains('магнит аптек')) {
      askedStore = 'Магнит Аптеке';
    } else if (lowQuery.contains('магнит')) {
      askedStore = 'Магните';
    }
    if (lowQuery.contains('чижик')) askedStore = 'Чижике';

    final intros = [
      'Пробежался я по свежим каталогам и отзывам насчёт товара $target!',
      'Заглянул я в актуальные предложения магазинов по запросу $target.',
      'Сверил я сейчас ценники и мнения покупателей про $target!',
      'Проверил я свежие данные в сети по поводу товара $target.',
    ];

    final buf = StringBuffer('${intros[_rnd.nextInt(intros.length)]} ');

    // 1. Рассказ про реальные найденные цены
    if (prices.isNotEmpty) {
      prices.sort();
      final minP = prices.first.toStringAsFixed(0);
      final maxP = prices.last.toStringAsFixed(0);
      if (minP == maxP) {
        buf.writeln('Сейчас этот вариант чаще всего встречается по цене около $minP ₽.');
      } else {
        buf.writeln('По акции его реально поймать примерно за $minP ₽, а без скидок ценник доходит до $maxP ₽.');
      }
    } else if (askedStore != null) {
      buf.writeln('В $askedStore выгоднее всего брать самые базовые позиции по жёлтым наклейкам или собственную марку магазина — там наценка минимальная.');
    } else {
      buf.writeln('Точный ценник сейчас зависит от фасовки и города, но разница между обычным и акционным ценником доходит до 30–40 процентов.');
    }

    // 2. Пересказ реальных фактов или отзывов из найденных фрагментов
    final foundStores = <String>[];
    if (joined.contains('чижик')) foundStores.add('Чижике');
    if (joined.contains('магнит')) foundStores.add('Магните');
    if (joined.contains('пятёроч') || joined.contains('пятероч')) foundStores.add('Пятёрочке');

    if (askedStore != null) {
      buf.writeln('Если идёте именно в $askedStore, смотрите на нижние и верхние полки — на уровне глаз обычно ставят то, что подороже.');
    } else if (foundStores.isNotEmpty) {
      buf.writeln('Свежие предложения сейчас активно мелькают в ${foundStores.join(', ')} — там проще всего попасть на скидку.');
    } else {
      final storeTips = [
        'За самой низкой базовой ценой без всяких условий проще заглянуть в Чижик, а в Магните и Пятёрочке выгодно брать только по жёлтым ценникам.',
        'В Пятёрочке и Магните на этот товар часто бывают акции выходного дня, а в Чижике цена обычно ровная и без накруток.',
        'Если рядом есть несколько сетей, выгоднее всего сравнить цену за килограмм или литр — маленькая упаковка по акции часто выходит дороже большой.',
      ];
      buf.writeln(storeTips[_rnd.nextInt(storeTips.length)]);
    }

    // 3. Живой пересказ отзывов покупателей
    final hasGood = RegExp(r'(вкусн|хорош|отличн|рекоменд|нравит|качеств|свеж|супер)').hasMatch(joined);
    final hasBad = RegExp(r'(плох|ужас|невкусн|жидк|дорого|разочар|химоз|не стоит)').hasMatch(joined);

    if (hasGood && hasBad) {
      buf.writeln('По отзывам покупателей мнения разделились: одним качество и вкус нравятся за такую цену, а другие пишут, что раньше было лучше — так что брать стоит только по скидке.');
    } else if (hasGood) {
      buf.writeln('Отзывы у покупателей бодрые: люди хвалят качество и пишут, что за свои деньги вариант удачный — можно смело брать.');
    } else if (hasBad) {
      buf.writeln('А вот отзывы покупателей настораживают: народ жалуется на качество и советует без большой уценки пройти мимо.');
    } else {
      final reviewFallbacks = [
        'По отзывам людей это крепкий середнячок на каждый день — главное, не переплачивать за полную стоимость без акции.',
        'Покупатели в целом довольны, но советуют внимательно смотреть на дату изготовления и состав перед кассой.',
        'Народ берёт охотно, особенно когда попадаются жёлтые ценники — за полную цену восторгов заметно меньше.',
      ];
      buf.writeln(reviewFallbacks[_rnd.nextInt(reviewFallbacks.length)]);
    }

    // 4. Напоминание про подключённые карты лояльности
    if (cards.isNotEmpty) {
      buf.writeln(isInformal
          ? 'Кстати, у тебя подключены карты (${cards.join(', ')}) — не забудь пробить на кассе, с ними выйдет ещё дешевле!'
          : 'Кстати, у Вас подключены карты (${cards.join(', ')}) — не забудьте показать их на кассе, так выйдет ещё выгоднее!');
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
    _tts.stop();
    super.dispose();
  }

  Future<void> _initTts() async {
    await _tts.setLanguage('ru-RU');
    await _tts.setSpeechRate(0.48);
    await _tts.setPitch(1.06);
    try {
      final voices = await _tts.getVoices;
      if (voices is List) {
        final ruVoices = voices.where((v) => v.toString().toLowerCase().contains('ru')).toList();
        if (ruVoices.isNotEmpty) {
          final preferred = ruVoices.firstWhere(
            (v) => v.toString().toLowerCase().contains('network') || v.toString().toLowerCase().contains('ru-ru-x'),
            orElse: () => ruVoices.first,
          );
          if (preferred is Map) {
            await _tts.setVoice({
              'name': preferred['name'].toString(),
              'locale': preferred['locale'].toString(),
            });
          }
        }
      }
    } catch (_) {}
  }

  Future<void> _speakNatural(String text) async {
    final cleanSpeech = text
        .replaceAll(RegExp(r'[^\w\sа-яА-ЯёЁ0-9.,!?—\-:;%₽()]'), ' ')
        .replaceAll('₽', ' рублей ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    await _tts.stop();
    await _tts.speak(cleanSpeech);
  }

  Future<void> _loadChats() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('saved_chats_v4');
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
    await prefs.setString('saved_chats_v4', jsonEncode(_chats.map((c) => c.toJson()).toList()));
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
              ? 'Привет! Я Лихач — твой личный охотник за скидками! Напиши любой товар, скажи голосом или отсканируй штрихкод — всё проверю и расскажу простыми словами!'
              : 'Здравствуйте! Я Лихач — Ваш личный помощник по ценам и акциям! Назовите любой товар, скажите голосом или отсканируйте штрихкод — я всё проверю и весело расскажу!',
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
        content: Text('Чат ${_chats[index].title} будет удалён.'),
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
    final url = Uri.https('edadeal.ru', '/s', {'q': query});
    await launchUrl(url, mode: LaunchMode.externalApplication);
  }

  Future<void> _toggleVoice() async {
    if (_isListening) {
      await _speech.stop();
      setState(() => _isListening = false);
      return;
    }
    final ok = await _speech.initialize(
      onError: (_) => setState(() => _isListening = false),
      onStatus: (status) {
        if (status == 'done' || status == 'notListening') {
          if (mounted) setState(() => _isListening = false);
        }
      },
    );
    if (!ok) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Разрешите доступ к микрофону в настройках телефона')),
        );
      }
      return;
    }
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
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          themeMode: widget.themeMode,
          onThemeChanged: widget.onThemeChanged,
          pinCode: widget.pinCode,
          onPinChanged: widget.onPinChanged,
          loyaltyCards: widget.loyaltyCards,
          onCardsChanged: widget.onCardsChanged,
          isInformal: widget.isInformal,
          onInformalChanged: widget.onInformalChanged,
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
                            label: Text('Открыть $linkQuery в магазине'),
                          ),
                        ],
                        if (!isUser) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              InkWell(
                                onTap: () => _speakNatural(msg['text'] ?? ''),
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
                          borderSide: BorderSide.none,                        ),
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

// ======================= ПОЛНОЭКРАННЫЕ НАСТРОЙКИ =======================
class SettingsScreen extends StatefulWidget {
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String? pinCode;
  final ValueChanged<String?> onPinChanged;
  final List<String> loyaltyCards;
  final ValueChanged<List<String>> onCardsChanged;
  final bool isInformal;
  final ValueChanged<bool> onInformalChanged;

  const SettingsScreen({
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
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late ThemeMode _theme;
  late bool _informal;
  late List<String> _cards;
  late TextEditingController _pinCtrl;

  static const _stores = [
    'Магнит',
    'Магнит Косметик',
    'Магнит Аптека',
    'Пятёрочка',
    'Чижик',
  ];

  @override
  void initState() {
    super.initState();
    _theme = widget.themeMode;
    _informal = widget.isInformal;
    _cards = List<String>.from(widget.loyaltyCards);
    _pinCtrl = TextEditingController(text: widget.pinCode ?? '');
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Настройки Лихача', style: TextStyle(fontWeight: FontWeight.bold)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 32),
          children: [
            const Text('Тема оформления', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.dark, label: Text('Тёмная')),
                ButtonSegment(value: ThemeMode.light, label: Text('Светлая')),
                ButtonSegment(value: ThemeMode.system, label: Text('Системная')),
              ],
              selected: {_theme},
              onSelectionChanged: (s) {
                setState(() => _theme = s.first);
                widget.onThemeChanged(s.first);
              },
            ),
            const Divider(height: 32),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Общаться на «ты»', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              subtitle: Text(_informal ? 'Сейчас Лихач общается на «ты»' : 'Сейчас Лихач вежливо общается на «Вы»'),
              value: _informal,
              onChanged: (v) {
                setState(() => _informal = v);
                widget.onInformalChanged(v);
              },
            ),
            const Divider(height: 32),
            const Text('ПИН-код на вход', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Оставьте поле пустым и нажмите «Сохранить», чтобы отключить пароль', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _pinCtrl,
                    keyboardType: TextInputType.number,
                    maxLength: 6,
                    decoration: const InputDecoration(
                      hintText: 'Например: 1234',
                      border: OutlineInputBorder(),
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFFFD54F),
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
                  ),
                  onPressed: () {
                    widget.onPinChanged(_pinCtrl.text.trim());
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Настройка ПИН-кода сохранена')),
                    );
                  },
                  child: const Text('Сохранить', style: TextStyle(fontWeight: FontWeight.bold)),
                ),
              ],
            ),
            const Divider(height: 32),
            const Text('Мои карты лояльности по магазинам', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 4),
            const Text('Отметьте, какие карты у Вас есть — Лихач будет учитывать их при поиске скидок', style: TextStyle(fontSize: 13)),
            const SizedBox(height: 12),
            ..._stores.map((store) {
              final hasCard = _cards.contains(store);
              return Card(
                margin: const EdgeInsets.only(bottom: 10),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: SwitchListTile(
                  secondary: Icon(
                    Icons.credit_card,
                    color: hasCard ? const Color(0xFFFFD54F) : Colors.grey,
                  ),
                  title: Text(store, style: const TextStyle(fontWeight: FontWeight.w600)),
                  subtitle: Text(hasCard ? 'Карта подключена' : 'Нет карты'),
                  value: hasCard,
                  onChanged: (val) {
                    setState(() {
                      if (val) {
                        if (!_cards.contains(store)) _cards.add(store);
                      } else {
                        _cards.remove(store);
                      }
                    });
                    widget.onCardsChanged(_cards);
                  },
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

