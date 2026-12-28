import 'package:flutter/widgets.dart';

/// Simple language options for non-technical users (Kabir 2026-12-28).
/// Every screen must be understandable in 5 seconds: simple words, no
/// technical words. Hindi + Roman Hinglish + simple English.
enum SplyzoLanguage {
  english('en', 'English'),
  hindi('hi', 'हिंदी'),
  hinglish('hinglish', 'Roman Hindi');

  const SplyzoLanguage(this.code, this.label);
  final String code;
  final String label;

  static SplyzoLanguage fromCode(String? code) => values.firstWhere(
        (l) => l.code == code,
        orElse: () => SplyzoLanguage.english,
      );
}

class SplyzoStrings {
  const SplyzoStrings(this.language);
  final SplyzoLanguage language;

  String _pick(String en, String hi, String hinglish) => switch (language) {
        SplyzoLanguage.english => en,
        SplyzoLanguage.hindi => hi,
        SplyzoLanguage.hinglish => hinglish,
      };

  String get home => _pick('Home', 'होम', 'Home');
  String get orders => _pick('Orders', 'ऑर्डर', 'Order');
  String get products => _pick('Products', 'प्रोडक्ट', 'Product');
  String get stock => _pick('Stock', 'स्टॉक', 'Stock');
  String get more => _pick('More', 'और', 'Aur');
  String get quotes => _pick('Price requests', 'रेट मांग', 'Rate maang');
  String get profile => _pick('My shop', 'मेरी दुकान', 'Meri dukaan');
  String get languageLabel => _pick('Language', 'भाषा', 'Bhasha');
  String get chooseLanguage =>
      _pick('Choose language', 'भाषा चुनें', 'Bhasha chunein');
  String get newOrders => _pick('new orders', 'नए ऑर्डर', 'naye order');
  String get yourProducts =>
      _pick('Your products', 'आपके प्रोडक्ट', 'Aapke product');
  String get productsHelp => _pick(
        'Add product, price and stock. Customer will see approved products.',
        'प्रोडक्ट, रेट और स्टॉक डालें। मंज़ूर प्रोडक्ट ग्राहक को दिखेगा।',
        'Product, rate aur stock daalein. Manzoor product customer ko dikhega.',
      );
  String get ordersHelp => _pick(
        'See new orders. Accept, pack and deliver.',
        'नए ऑर्डर देखें। स्वीकार करें, पैक करें, डिलीवरी करें।',
        'Naye order dekhein. Accept karein, pack karein, delivery karein.',
      );
  String get quotesHelp => _pick(
        'Customer asked price. Send your best rate.',
        'ग्राहक ने रेट मांगा है। अपना सही रेट भेजें।',
        'Customer ne rate manga hai. Apna sahi rate bhejein.',
      );
  String get profileHelp => _pick(
        'Shop details, delivery area, timing and payment.',
        'दुकान की जानकारी, डिलीवरी इलाका, समय और पेमेंट।',
        'Dukaan ki jaankari, delivery ilaaka, samay aur payment.',
      );
  String get signOut => _pick('Sign out', 'बाहर निकलें', 'Baher niklein');
  String get refresh => _pick('Refresh', 'फिर देखें', 'Phir dekhein');
  String get applications =>
      _pick('My applications', 'मेरी अर्ज़ी', 'Meri arzi');
  String get verified => _pick('Approved', 'मंज़ूर', 'Manzoor');
  String get documentsNext => _pick(
        'Next step: upload shop documents. Admin will check and approve.',
        'अगला कदम: दुकान के कागज़ अपलोड करें। एडमिन जांचकर मंज़ूरी देगा।',
        'Agla kadam: dukaan ke kagaz upload karein. Admin check karke manzoori dega.',
      );
  String get quantity => _pick('Quantity', 'मात्रा', 'Matra');
  String get increaseQuantity =>
      _pick('Increase quantity', 'मात्रा बढ़ाएं', 'Matra badhayein');
  String get decreaseQuantity =>
      _pick('Decrease quantity', 'मात्रा घटाएं', 'Matra ghatayein');
  String get deliveryAreas =>
      _pick('Delivery areas', 'डिलीवरी इलाका', 'Delivery ilaaka');
  String get returnsReviews =>
      _pick('Returns and reviews', 'वापसी और राय', 'Wapsi aur raay');
  String get finance =>
      _pick('Payment and bills', 'पेमेंट और बिल', 'Payment aur bill');
  String get financeHelp => _pick(
        'Cash, bank payment and bills.',
        'कैश, बैंक पेमेंट और बिल।',
        'Cash, bank payment aur bill.',
      );
  String get addProduct =>
      _pick('Add a product', 'प्रोडक्ट जोड़ें', 'Product jodein');
  String get searchProducts => _pick(
      'Search your products', 'अपना प्रोडक्ट खोजें', 'Apna product khojein');
  String get acceptOrder =>
      _pick('Accept order', 'ऑर्डर स्वीकार करें', 'Order accept karein');
  String get languageSaveFailed => _pick(
        'Language choice could not be saved.',
        'भाषा की पसंद सेव नहीं हुई।',
        'Bhasha ki pasand save nahi hui.',
      );

  String get languageLoadFailed => _pick(
        'Language choice could not be loaded.',
        'भाषा की पसंद लोड नहीं हुई।',
        'Bhasha ki pasand load nahi hui.',
      );
  String get close => _pick('Close', 'बंद करें', 'Band karo');

  String get fixAndResend => _pick(
      'Fix and send again', 'ठीक करके फिर भेजें', 'Theek karke dobara bhejo');
  String get shopName => _pick('Shop name', 'दुकान का नाम', 'Dukaan ka naam');
  String get legalName => _pick(
      'Full business name', 'बिज़नेस का पूरा नाम', 'Business ka poora naam');
  String get mobileNumber =>
      _pick('Mobile number', 'मोबाइल नंबर', 'Mobile number');
  String get gstType => _pick('GST type', 'GST का प्रकार', 'GST type');
  String get gstNumber => _pick('GST number', 'GST नंबर', 'GST number');
  String get gstRegular => _pick('GST regular', 'GST रेगुलर', 'GST regular');
  String get gstComposition =>
      _pick('GST composition', 'GST कंपोज़िशन', 'GST composition');
  String get gstUnregistered => _pick('No GST', 'GST नहीं है', 'GST nahi hai');
  String get gstExempt => _pick('GST exempt', 'GST से छूट', 'GST exempt');
  String get addressLine1 => _pick('Address', 'पता', 'Pata');
  String get addressLine2 => _pick('Address line 2 (optional)',
      'पता लाइन 2 (चाहें तो)', 'Pata line 2 (optional)');
  String get city => _pick('City', 'शहर', 'Sheher');
  String get stateName => _pick('State', 'राज्य', 'Rajya');
  String get pinCode => _pick('PIN code', 'पिन कोड', 'PIN code');
  String get whatFixed =>
      _pick('What did you fix?', 'क्या ठीक किया?', 'Kya theek kiya?');
  String get whatFixedHelp => _pick('Write at least 8 letters.',
      'कम से कम 8 अक्षर लिखें।', 'Kam se kam 8 akshar likho.');
  String get cancel => _pick('Cancel', 'रद्द करें', 'Cancel karo');
  String get sendAgain => _pick('Send again', 'फिर भेजें', 'Dobara bhejo');
  String get correctionHelp => _pick(
      'Fix the mistake, add the right document, then send again. If you change business name or GST, documents will be checked again.',
      'गलती ठीक करें, सही कागज़ लगाएं, फिर भेजें। बिज़नेस नाम या GST बदलने पर कागज़ फिर जांचे जाएंगे।',
      'Galti theek karo, sahi document lagao, phir dobara bhejo. Business naam ya GST badla to document phir check honge.');
  String get adminMessageMissing => _pick(
      'See the admin message below. If not clear, call support.',
      'नीचे एडमिन का संदेश देखें। समझ न आए तो सपोर्ट को कॉल करें।',
      'Neeche admin ka message dekho. Samajh na aaye to support ko call karo.');
  String get back => _pick('Back', 'पीछे', 'Peeche');
  String get refreshApplications => _pick(
      'Refresh applications', 'अर्ज़ी फिर देखें', 'Application phir dekho');
  String get accountActions =>
      _pick('Account actions', 'खाते के काम', 'Account ke kaam');
  String get notifications => _pick('Notifications', 'सूचनाएं', 'Suchnaein');
  String get getSupport => _pick('Get support', 'मदद लें', 'Madad lo');
  String get clearSearch =>
      _pick('Clear search', 'खोज साफ़ करें', 'Search saaf karo');
  String get searchMaterials =>
      _pick('Search materials', 'सामान खोजें', 'Samaan khojo');
  String get previousPhoto =>
      _pick('Previous photo', 'पिछली फोटो', 'Pichli photo');
  String get nextPhoto => _pick('Next photo', 'अगली फोटो', 'Agli photo');
  String get removeItem => _pick('Remove item', 'सामान हटाएं', 'Samaan hatao');

  String get categories => _pick('Categories', 'सामान के प्रकार', 'Samaan ke type');
  String get cart => _pick('Cart', 'टोकरी', 'Tokri');
  String get customerProfile => _pick('Profile', 'मेरा खाता', 'Mera account');
  String get add => _pick('ADD', 'जोड़ें', 'Jodein');
  String get chooseSupplier => _pick('Choose nearby supplier', 'पास का दुकानदार चुनें', 'Paas ka dukaan-daar chunein');
  String get cashOnDelivery => _pick('Cash when material arrives', 'सामान आने पर कैश दें', 'Samaan aane par cash dein');
  String get viewOffers => _pick('See suppliers', 'दुकानदार देखें', 'Dukaan-daar dekhein');

  /// Every user-facing string, for missing-translation CI checks.
  List<String> get allValues => [
        home,
        orders,
        products,
        stock,
        more,
        quotes,
        profile,
        languageLabel,
        chooseLanguage,
        newOrders,
        yourProducts,
        productsHelp,
        ordersHelp,
        quotesHelp,
        profileHelp,
        signOut,
        refresh,
        applications,
        verified,
        documentsNext,
        documentChecklist,
        quantity,
        increaseQuantity,
        decreaseQuantity,
        deliveryAreas,
        returnsReviews,
        finance,
        financeHelp,
        addProduct,
        searchProducts,
        acceptOrder,
        languageSaveFailed,
        languageLoadFailed,
        close,
        fixAndResend,
        shopName,
        legalName,
        mobileNumber,
        gstType,
        gstNumber,
        gstRegular,
        gstComposition,
        gstUnregistered,
        gstExempt,
        addressLine1,
        addressLine2,
        city,
        stateName,
        pinCode,
        whatFixed,
        whatFixedHelp,
        cancel,
        sendAgain,
        correctionHelp,
        adminMessageMissing,
        back,
        refreshApplications,
        accountActions,
        notifications,
        getSupport,
        clearSearch,
        searchMaterials,
        previousPhoto,
        nextPhoto,
        removeItem,
        categories,
        cart,
        customerProfile,
        add,
        chooseSupplier,
        cashOnDelivery,
        viewOffers,
      ];

  String get documentChecklist => _pick(
        'Keep ready: shop registration paper, GST paper (if you have GST). Photo or PDF.',
        'तैयार रखें: दुकान रजिस्ट्रेशन कागज़, GST कागज़ (अगर GST है)। फोटो या PDF।',
        'Taiyaar rakhein: dukaan registration kagaz, GST kagaz (agar GST hai). Photo ya PDF.',
      );
}

class SplyzoLanguageScope extends InheritedWidget {
  const SplyzoLanguageScope({
    super.key,
    required this.language,
    this.onLanguageChanged,
    required super.child,
  });
  final SplyzoLanguage language;
  final ValueChanged<SplyzoLanguage>? onLanguageChanged;

  static SplyzoLanguageScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<SplyzoLanguageScope>();

  static SplyzoLanguage languageOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SplyzoLanguageScope>()
          ?.language ??
      SplyzoLanguage.english;

  static ValueChanged<SplyzoLanguage>? onLanguageChangedOf(
          BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<SplyzoLanguageScope>()
          ?.onLanguageChanged;

  static SplyzoStrings of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<SplyzoLanguageScope>();
    return SplyzoStrings(scope?.language ?? SplyzoLanguage.english);
  }

  @override
  bool updateShouldNotify(SplyzoLanguageScope old) =>
      old.language != language || old.onLanguageChanged != onLanguageChanged;
}

extension SplyzoStringsContext on BuildContext {
  SplyzoStrings get splyzo => SplyzoLanguageScope.of(this);
}
