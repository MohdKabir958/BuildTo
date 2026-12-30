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

/// Serializes language saves: writes run one at a time in pick order, so a
/// slow earlier write can never overwrite a later pick (last pick wins).
/// Each save future completes with its own result; one failure does not
/// block or fail the next save.
class SerializedLanguageSaver {
  SerializedLanguageSaver(this._write);
  final Future<void> Function(SplyzoLanguage language) _write;
  Future<void> _chain = Future<void>.value();

  Future<void> save(SplyzoLanguage language) {
    final result = _chain.then((_) => _write(language));
    // Keep the chain alive after a failure without swallowing the caller's
    // own error (returned via [result]).
    _chain = result.then((_) {}, onError: (Object _) {});
    return result;
  }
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
  String get quotes => _pick('Price requests', 'रेट की मांग', 'Rate ki maang');
  String get profile => _pick('My shop', 'मेरी दुकान', 'Meri dukaan');
  String get languageLabel => _pick('Language', 'भाषा', 'Bhasha');
  String get chooseLanguage =>
      _pick('Choose language', 'भाषा चुनें', 'Bhasha chunein');
  String get newOrders => _pick('new orders', 'नए ऑर्डर', 'naye order');
  String get yourProducts =>
      _pick('Your products', 'आपके प्रोडक्ट', 'Aapke product');
  String get productsHelp => _pick(
        'Add product, price and stock. Customer will see approved products.',
        'प्रोडक्ट, रेट और स्टॉक डालें। मंज़ूर हुए प्रोडक्ट ग्राहकों को दिखेंगे।',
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
        'दुकान की जानकारी, डिलीवरी के इलाके, समय और पेमेंट।',
        'Dukaan ki jaankari, delivery ilaaka, samay aur payment.',
      );
  String get signOut => _pick('Sign out', 'लॉग आउट करें', 'Log out karein');
  String get refresh => _pick('Refresh', 'फिर देखें', 'Phir dekhein');
  String get applications =>
      _pick('My applications', 'मेरी अर्ज़ियां', 'Meri arziyaan');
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
      _pick('Delivery areas', 'डिलीवरी के इलाके', 'Delivery ke ilaake');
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
        'Language could not be saved. Please try again.',
        'भाषा सेव नहीं हुई। फिर कोशिश करें।',
        'Bhasha save nahi hui. Phir try karein.',
      );

  String get languageLoadFailed => _pick(
        'Saved language could not be loaded.',
        'सेव की हुई भाषा लोड नहीं हुई।',
        'Save ki hui bhasha load nahi hui.',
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
  String get back => _pick('Back', 'वापस', 'Wapas');
  String get refreshApplications => _pick(
      'Refresh applications', 'अर्ज़ियां फिर देखें', 'Arziyaan phir dekhein');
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

  String get categories =>
      _pick('Categories', 'सामान के प्रकार', 'Samaan ke type');
  String get cart => _pick('Cart', 'टोकरी', 'Tokri');
  String get customerProfile => _pick('Profile', 'मेरा खाता', 'Mera account');
  String get add => _pick('ADD', 'जोड़ें', 'Jodein');
  String get chooseSupplier => _pick('Choose nearby supplier',
      'पास का दुकानदार चुनें', 'Paas ka dukaan-daar chunein');
  String get cashOnDelivery => _pick('Cash when material arrives',
      'सामान आने पर कैश दें', 'Samaan aane par cash dein');
  String get codCancelledDoNotCollect => _pick(
        'Order cancelled. Do not collect cash for this order.',
        'ऑर्डर रद्द हो गया है। इस ऑर्डर के लिए कैश न लें।',
        'Order cancel ho gaya hai. Is order ke liye cash mat lo.',
      );
  String get codDisputedCheckFinance => _pick(
        'Cash collection is disputed. Check Payment and bills before collecting again.',
        'कैश लेने पर विवाद है। फिर कैश लेने से पहले पेमेंट और बिल देखें।',
        'Cash lene par vivaad hai. Dobara cash lene se pehle Payment aur bill dekho.',
      );
  String get viewOffers =>
      _pick('See suppliers', 'दुकानदार देखें', 'Dukaan-daar dekhein');

  // Batch 5: alerts, contact, timing, GPS, support (simple 5-second words).
  String get callNow => _pick('Call', 'कॉल करें', 'Call karo');
  String get whatsApp => _pick('WhatsApp', 'व्हाट्सएप', 'WhatsApp');
  String get helpSupport => _pick('Help & support', 'मदद', 'Madad');
  String get supportUnavailable => _pick(
      'Support number is not added yet. Send a message below.',
      'सपोर्ट नंबर अभी नहीं है। नीचे संदेश भेजें।',
      'Support number abhi nahi hai. Neeche message bhejo.');
  String get couldNotOpen => _pick('Could not open. Try again.',
      'खुल नहीं पाया। फिर कोशिश करें।', 'Khul nahi paya. Phir try karo.');
  String get noUpdatesYet =>
      _pick('No new updates', 'कोई नई सूचना नहीं', 'Koi nayi suchna nahi');
  String get updatesHere => _pick('Order updates will come here.',
      'ऑर्डर की सूचना यहाँ आएगी।', 'Order ki suchna yahan aayegi.');
  String get markRead =>
      _pick('Mark as read', 'पढ़ा मान लें', 'Padha maan lein');
  String get readDone => _pick('Read', 'पढ़ा', 'Padha');
  String get viewOrder => _pick('View order', 'ऑर्डर देखें', 'Order dekho');
  String get viewRequest =>
      _pick('View request', 'रेट की मांग देखें', 'Rate ki maang dekhein');
  String get openUpdate => _pick('Open', 'खोलें', 'Kholo');
  String get timeLeft => _pick('Time left', 'बचा समय', 'Bacha samay');
  String get acceptTimeLeft =>
      _pick('Accept order in', 'ऑर्डर स्वीकार करें', 'Order accept karo');
  String get quoteTimeLeft =>
      _pick('Price valid for', 'रेट इतनी देर सही है', 'Rate itni der sahi hai');
  String get timeOver => _pick('Time is over', 'समय खत्म', 'Samay khatam');
  String get today => _pick('Today', 'आज', 'Aaj');
  String get tomorrow => _pick('Tomorrow', 'कल', 'Kal');
  String get deliveryTime =>
      _pick('Delivery time', 'डिलीवरी का समय', 'Delivery ka samay');
  String get waitingSupplier => _pick(
      'Waiting for supplier to confirm delivery time',
      'दुकानदार डिलीवरी का समय बताएगा',
      'Dukaan-daar delivery samay batayega');
  String get chooseAddressFirst => _pick('Choose delivery address first',
      'पहले डिलीवरी पता चुनें', 'Pehle delivery pata chuno');
  String get priceAfterAddress => _pick('Price will show after address',
      'पता चुनने पर रेट दिखेगा', 'Pata chunne par rate dikhega');
  String get deliveryFee =>
      _pick('Delivery charge', 'डिलीवरी चार्ज', 'Delivery charge');
  String get minimumOrder =>
      _pick('Minimum order', 'कम से कम ऑर्डर', 'Kam se kam order');
  String get addToCart =>
      _pick('Add to cart', 'टोकरी में डालें', 'Tokri mein daalo');
  String get chooseSupplierShort =>
      _pick('Choose supplier', 'दुकानदार चुनें', 'Dukaan-daar chuno');
  String get loadingOffers =>
      _pick('Loading offers…', 'रेट आ रहे हैं…', 'Rate aa rahe hain…');
  String get noOffersAvailable =>
      _pick('No offers available', 'अभी कोई रेट नहीं', 'Abhi koi rate nahi');
  String get moreSuppliers =>
      _pick('More suppliers', 'और दुकानदार', 'Aur dukaan-daar');
  String get requestBulkQuote => _pick('Request a bulk quote',
      'ज्यादा सामान का रेट मांगें', 'Zyada samaan ka rate maango');
  String get chooseSupplierOffer => _pick('Choose a supplier offer',
      'दुकानदार का रेट चुनें', 'Dukaan-daar ka rate chuno');
  String get noNearbySupplier => _pick(
      'No nearby supplier for this address',
      'इस पते के पास कोई दुकानदार नहीं',
      'Is pate ke paas koi dukaan-daar nahi');
  String get gpsTitle =>
      _pick('Use your location?', 'आपकी लोकेशन लें?', 'Aapki location lein?');
  String get gpsBody => _pick(
      'We save it only with your address, so delivery reaches the right place. You can say no.',
      'यह सिर्फ आपके पते के साथ सेव होगी, ताकि डिलीवरी सही जगह पहुंचे। आप मना कर सकते हैं।',
      'Ye sirf aapke pate ke saath save hogi, taaki delivery sahi jagah pahunche. Aap mana kar sakte ho.');
  String get gpsUse =>
      _pick('Use current location', 'हाँ, लोकेशन लें', 'Haan, location lo');
  String get gpsNo => _pick('Search delivery location', 'नहीं, पता खुद लिखें',
      'Nahi, pata khud likhein');
  String get gpsSaved => _pick('Location saved with address',
      'लोकेशन पते के साथ सेव है', 'Location pate ke saath save hai');
  String get gpsRemove =>
      _pick('Remove saved location', 'सेव लोकेशन हटाएं', 'Save location hatao');
  String get gpsWeak => _pick(
      'Location is not clear. Type address or try outside.',
      'लोकेशन ठीक से नहीं मिली। पता लिखें या बाहर जाकर कोशिश करें।',
      'Location saaf nahi hai. Pata likho ya bahar jaakar try karo.');
  String get customerContact =>
      _pick('Customer number', 'ग्राहक का नंबर', 'Customer ka number');
  String get supplierContact =>
      _pick('Supplier number', 'दुकानदार का नंबर', 'Dukaan-daar ka number');
  String get supplierNumberAfterAccept => _pick(
      'Supplier number will show after supplier accepts your order.',
      'दुकानदार ऑर्डर स्वीकार करेगा, तब उसका नंबर दिखेगा।',
      'Dukaan-daar order accept karega, tab uska number dikhega.');
  String get payOnline =>
      _pick('Pay online', 'ऑनलाइन पेमेंट', 'Online payment');
  String get paymentMethod => _pick(
      'How will you pay?', 'पेमेंट कैसे करेंगे?', 'Payment kaise karoge?');
  String get materials => _pick('Materials', 'सामान', 'Samaan');
  String get shopByCategory => _pick('Shop by Category',
      'सामान के प्रकार से चुनें', 'Samaan ke type se chuno');
  String get exploreMaterials =>
      _pick('Explore Materials', 'सामान देखें', 'Samaan dekho');
  String get seeAll => _pick('View all', 'सब देखें', 'Sab dekho');
  String get bulkQuote => _pick('Get a bulk quote', 'ज़्यादा सामान का रेट लें',
      'Zyada samaan ka rate lo');
  String get myAddresses =>
      _pick('Delivery addresses', 'डिलीवरी पते', 'Delivery pate');
  String get projectsSites =>
      _pick('Projects & sites', 'प्रोजेक्ट और साइट', 'Project aur site');
  String get bulkQuotes =>
      _pick('Bulk quotations', 'ज़्यादा सामान के रेट', 'Zyada samaan ke rate');
  String get mySuggestions => _pick(
      'My product suggestions', 'मेरे सुझाए प्रोडक्ट', 'Mere sujhaye product');
  String get savedOffers => _pick('Saved supplier offers',
      'सेव किए दुकानदार रेट', 'Save kiye dukaan-daar rate');
  String get returnPolicy => _pick('Return & refund policy',
      'वापसी और रिफंड के नियम', 'Wapsi aur refund ke niyam');
  String get privacyPolicy =>
      _pick('Privacy policy', 'प्राइवेसी के नियम', 'Privacy ke niyam');
  String get signIn => _pick('Sign in', 'साइन इन करें', 'Sign in karo');
  String get createAccount =>
      _pick('Create account', 'खाता बनाएं', 'Account banao');
  String get yourOrders => _pick('Your orders', 'आपके ऑर्डर', 'Aapke order');
  String get reviewOrder =>
      _pick('Review your order', 'ऑर्डर जांच लें', 'Order check kar lo');
  String get deliveryAddress =>
      _pick('Delivery address', 'डिलीवरी पता', 'Delivery pata');
  String get checkPrice => _pick('Check delivery & final price',
      'डिलीवरी और पक्का रेट देखें', 'Delivery aur pakka rate dekho');
  String get placeOrder => _pick('Place order', 'ऑर्डर भेजें', 'Order bhejo');
  String get orderHelp => _pick('Get help with this order',
      'इस ऑर्डर में मदद लें', 'Is order mein madad lo');
  String get newOrderAlert => _pick('New order! Please accept soon.',
      'नया ऑर्डर! जल्दी स्वीकार करें।', 'Naya order! Jaldi accept karo.');

  // Batch 6: vendor welcome / sign-in / access stages / supplier picker.
  String get loading => _pick('Loading', 'रुकें', 'Rukein');
  String get supplierAppTitle =>
      _pick('Splyzo Supplier', 'Splyzo दुकानदार', 'Splyzo Dukaan-daar');
  String get brandTagline => _pick(
      'Splyzo — Your building needs, just nearby.',
      'Splyzo — बिल्डिंग का सामान, आपके पास।',
      'Splyzo — building ka samaan, aapke paas.');
  String get checkingAccountAccess => _pick('Checking account access…',
      'खाते की जांच हो रही है…', 'Account ki check ho rahi hai…');
  String get retryConnection =>
      _pick('Retry connection', 'फिर कोशिश करें', 'Phir try karo');
  String get secureSetupTitle => _pick(
      'Secure setup required', 'सुरक्षित सेटअप चाहिए', 'Safe setup chahiye');
  String get secureSetupBody => _pick(
      'Sign-in is not ready on this phone. Please ask Splyzo support for help.',
      'इस फोन पर साइन इन तैयार नहीं है। Splyzo सपोर्ट से मदद लें।',
      'Is phone par sign in taiyaar nahi hai. Splyzo support se madad lo.');
  String get retrySetup =>
      _pick('Retry setup', 'फिर कोशिश करें', 'Phir try karo');
  String get verifyingAccountTitle => _pick(
      'Verifying your supplier account',
      'आपके दुकान खाते की जांच हो रही है',
      'Aapke dukaan account ki check ho rahi hai');
  String get verifyingAccountBody => _pick(
      'Checking your account. Please wait.',
      'खाते की जांच हो रही है। थोड़ा रुकें।',
      'Account check kar rahe hain. Thoda ruko.');
  String get cancelReturnWelcome => _pick('Cancel and return to welcome',
      'रद्द करें, वापस जाएं', 'Cancel karo, wapas jao');
  String get welcomeSupplierTitle => _pick('Welcome to Splyzo Supplier',
      'Splyzo दुकानदार में स्वागत है', 'Splyzo Dukaan-daar mein swagat hai');
  String get welcomeSupplierBody => _pick(
      'Already have an account? Sign in. New here? Create an account and register your shop.',
      'खाता है तो साइन इन करें। नए हैं तो खाता बनाएं और दुकान जोड़ें।',
      'Account hai to sign in karo. Naye ho to account banao aur dukaan jodo.');
  String get accountReadyTitle => _pick('Your account is ready',
      'आपका खाता तैयार है', 'Aapka account taiyaar hai');
  String get accountReadyBody => _pick(
      'Register your shop, or check an application you already sent.',
      'अपनी दुकान जोड़ें, या भेजी हुई अर्ज़ी देखें।',
      'Apni dukaan jodo, ya bheji hui arzi dekho.');
  String get accessDeniedTitle => _pick('Supplier access unavailable',
      'दुकान का खाता नहीं खुला', 'Dukaan ka account nahi khula');
  String get accessDeniedBody => _pick(
      'You cannot open this shop now. Ask Splyzo support, or sign in with another account.',
      'आप यह दुकान अभी नहीं खोल सकते। Splyzo सपोर्ट से पूछें, या दूसरे खाते से साइन इन करें।',
      'Aap ye dukaan abhi nahi khol sakte. Splyzo support se poochho, ya dusre account se sign in karo.');
  String get sessionExpiredTitle => _pick('Session expired',
      'लॉगिन का समय खत्म हो गया', 'Login ka samay khatam ho gaya');
  String get sessionExpiredBody => _pick('Please sign in again.',
      'कृपया फिर साइन इन करें।', 'Phir se sign in karo.');
  String get cannotVerifyTitle => _pick('Cannot verify your access',
      'खाते की जांच नहीं हुई', 'Account ki check nahi hui');
  String get cannotVerifyBody => _pick(
      'Check your internet and try again. Your shop details are safe.',
      'इंटरनेट देखें और फिर कोशिश करें। दुकान की जानकारी सुरक्षित है।',
      'Internet dekho aur phir try karo. Dukaan ki jaankari safe hai.');
  String get connectionSetupTitle => _pick('Connection setup needs attention',
      'कनेक्शन में दिक्कत है', 'Connection mein dikkat hai');
  String get connectionSetupBody => _pick(
      'Your account is safe. Try again, or go back to sign in.',
      'आपका खाता सुरक्षित है। फिर कोशिश करें, या साइन इन पर वापस जाएं।',
      'Aapka account safe hai. Phir try karo, ya sign in par wapas jao.');
  String get accessUnavailableTitle =>
      _pick('Access unavailable', 'खाता नहीं खुला', 'Account nahi khula');
  String get accessUnavailableBody => _pick(
      'We must check your shop account first.',
      'पहले आपका दुकान खाता जांचना होगा।',
      'Pehle aapka dukaan account check karna hoga.');
  String get signInMyAccount => _pick('Sign in to my account',
      'मेरे खाते में साइन इन करें', 'Mere account mein sign in karo');
  String get createNewAccount =>
      _pick('Create a new account', 'नया खाता बनाएं', 'Naya account banao');
  String get openSupplierApplications => _pick('Open supplier applications',
      'दुकान की अर्ज़ी खोलें', 'Dukaan ki arzi kholo');
  String get recheckApproval => _pick('Recheck admin approval',
      'मंज़ूरी फिर जांचें', 'Manzoori phir check karo');
  String get signOutChangeAccount => _pick('Sign out / change account',
      'बाहर निकलें / खाता बदलें', 'Baher niklo / account badlo');
  String get retryVerification =>
      _pick('Retry secure verification', 'फिर जांच करें', 'Phir check karo');
  String get signOutBackWelcome => _pick('Sign out / Back to welcome',
      'बाहर निकलें / वापस जाएं', 'Baher niklo / wapas jao');
  String get signedInAs =>
      _pick('Signed in as', 'इस ईमेल से साइन इन', 'Is email se sign in');
  String get connectingSecurely => _pick(
      'Connecting. If it fails, try again.',
      'कनेक्ट हो रहे हैं। न हो तो फिर कोशिश करें।',
      'Jod rahe hain. Na ho to phir try karo.');
  String get secureSupplierWorkspace => _pick(
      'Splyzo • Secure supplier workspace',
      'Splyzo • दुकानदार का सुरक्षित खाता',
      'Splyzo • Dukaan-daar ka safe account');
  String get chooseSupplierTitle =>
      _pick('Choose your supplier', 'अपनी दुकान चुनें', 'Apni dukaan chuno');
  String get chooseSupplierBody => _pick(
      'Pick one shop. We will check it before opening.',
      'एक दुकान चुनें। खोलने से पहले हम जांच करेंगे।',
      'Ek dukaan chuno. Kholne se pehle hum check karenge.');
  String get supplierLabel => _pick('Supplier', 'दुकान', 'Dukaan');
  String get roleLabel => _pick('Role', 'आपका काम', 'Aapka kaam');
  String get supplierNamesNote => _pick(
      'Shop name is not here yet, so we show the shop number.',
      'दुकान का नाम अभी यहाँ नहीं है, इसलिए दुकान नंबर दिखा रहे हैं।',
      'Dukaan ka naam abhi yahan nahi hai, isliye dukaan number dikha rahe hain.');

  // Batch 6: customer notification wording for known server events.
  String get loadEarlierUpdates => _pick(
      'Load earlier updates', 'पुरानी सूचनाएं देखें', 'Purani suchnaein dekho');
  String get payPendingTitle => _pick(
      'Pay to confirm order',
      'ऑर्डर पक्का करने के लिए पेमेंट करें',
      'Order pakka karne ke liye payment karo');
  String get payPendingBody => _pick(
      'Please pay. Then your order is confirmed.',
      'पेमेंट करें। फिर ऑर्डर पक्का होगा।',
      'Payment karo. Phir order pakka hoga.');
  String get orderCancelledTitle =>
      _pick('Order cancelled', 'ऑर्डर रद्द हो गया', 'Order cancel ho gaya');
  String get orderCancelledBody => _pick('Your material order was cancelled.',
      'आपका सामान ऑर्डर रद्द हो गया।', 'Aapka samaan order cancel ho gaya.');
  String get orderExpiredTitle =>
      _pick('Order time over', 'ऑर्डर का समय खत्म', 'Order ka samay khatam');
  String get orderExpiredBody => _pick(
      'This order ended. Please order again.',
      'यह ऑर्डर खत्म हो गया। फिर ऑर्डर करें।',
      'Ye order khatam ho gaya. Phir order karo.');
  String get paymentDoneTitle => _pick('Payment done, order confirmed',
      'पेमेंट हो गया, ऑर्डर पक्का', 'Payment ho gaya, order pakka');
  String get paymentDoneBody => _pick(
      'We got your payment. Your order is confirmed.',
      'पेमेंट मिल गया। ऑर्डर पक्का है।',
      'Payment mil gaya. Order pakka hai.');
  String get codSelectedBody => _pick(
      'Your order is confirmed. Pay cash when material arrives.',
      'ऑर्डर पक्का है। सामान आने पर कैश दें।',
      'Order pakka hai. Samaan aane par cash do.');
  String get supplierAcceptedTitle => _pick('Supplier accepted your order',
      'दुकानदार ने ऑर्डर मान लिया', 'Dukaan-daar ne order maan liya');
  String get supplierAcceptedBody => _pick(
      'The shop will get your material ready for delivery.',
      'दुकान डिलीवरी के लिए सामान तैयार करेगी।',
      'Dukaan delivery ke liye samaan taiyaar karegi.');
  String get supplierRejectedTitle => _pick('Supplier cannot supply this order',
      'दुकानदार यह ऑर्डर नहीं दे सकता', 'Dukaan-daar ye order nahi de sakta');
  String get supplierRejectedBody => _pick(
      'This order was refused. If you paid online, money will come back.',
      'यह ऑर्डर मना हो गया। ऑनलाइन पेमेंट किया था तो पैसे वापस आएंगे।',
      'Ye order mana ho gaya. Online payment kiya tha to paise wapas aayenge.');
  String get deliveryConfirmedTitle => _pick('Delivery time confirmed',
      'डिलीवरी समय पक्का है', 'Delivery samay pakka hai');
  String get deliveryConfirmedBody => _pick(
      'The shop confirmed delivery time. Check it and place your order.',
      'दुकान ने डिलीवरी समय पक्का किया। देखें और ऑर्डर भेजें।',
      'Dukaan ne delivery samay pakka kiya. Dekho aur order bhejo.');
  String get deliveryCancelledTitle => _pick('Delivery time cancelled',
      'डिलीवरी समय रद्द हो गया', 'Delivery samay cancel ho gaya');
  String get deliveryCancelledBody => _pick(
      'The shop cancelled this delivery time. Please ask for a new time.',
      'दुकान ने यह डिलीवरी समय रद्द किया। नया समय मांगें।',
      'Dukaan ne ye delivery samay cancel kiya. Naya samay maango.');
  String get supplierOrderCancelledTitle => _pick('Supplier order cancelled',
      'दुकान का ऑर्डर रद्द हो गया', 'Dukaan ka order cancel ho gaya');
  String get supplierOrderCancelledBody => _pick(
      'One shop order was cancelled. If you paid online, money will come back.',
      'एक दुकान ऑर्डर रद्द हो गया। ऑनलाइन पेमेंट किया था तो पैसे वापस आएंगे।',
      'Ek dukaan order cancel ho gaya. Online payment kiya tha to paise wapas aayenge.');
  String get cannotReorderTitle => _pick('Cannot reorder everything',
      'सब कुछ फिर ऑर्डर नहीं होगा', 'Sab kuch phir order nahi hoga');
  String get ok => _pick('OK', 'ठीक है', 'Theek hai');
  String get addMaterialsTitle => _pick('Add these materials to your cart?',
      'यह सामान कार्ट में डालें?', 'Ye samaan cart mein daalein?');
  String get goBack => _pick('Go back', 'वापस जाएं', 'Wapas jao');
  String get addAll => _pick('Add all', 'सब डालें', 'Sab daalo');
  String get keepGps => _pick('Keep GPS', 'GPS रखें', 'GPS rakho');
  String get gpsRemovedAddressChanged => _pick(
      'Saved GPS location will be removed because the address changed.',
      'पता बदल गया, इसलिए सेव GPS लोकेशन हट जाएगी।',
      'Address badal gaya, isliye saved GPS location hat jayegi.');

  // Batch 7: units, status, notices, COD, banner, reorder, GPS consent.
  String get hourUnit => _pick('hr', 'घंटा', 'ghanta');
  String get minuteUnit => _pick('min', 'मिनट', 'minute');
  String get secondUnit => _pick('sec', 'सेकंड', 'second');
  String get statusSuffix => _pick('status', 'स्थिति', 'status');
  String get statusUnknown =>
      _pick('Status update', 'स्थिति की सूचना', 'Status ki suchna');
  String get viewSupport => _pick('View support', 'मदद देखें', 'Madad dekho');
  String get viewSuggestion =>
      _pick('View suggestion', 'सुझाव देखें', 'Sujhav dekho');
  String get continueCheckout =>
      _pick('Continue checkout', 'ऑर्डर आगे बढ़ाएं', 'Order aage badhao');
  String get loadMore => _pick('Load more', 'और देखें', 'Aur dekho');
  String get moreListItemsExist => _pick('More items exist beyond this list.',
      'इस सूची से आगे और आइटम हैं।', 'Is list se aage aur items hain.');
  String get retry => _pick('Retry', 'फिर कोशिश करें', 'Phir try karo');
  String get bannerTitle => _pick('Building materials from trusted suppliers',
      'भरोसेमंद दुकानदारों से सामान', 'Bharosemand dukaan-daar se samaan');
  String get bannerTitleAuth => _pick(
      'India’s trusted building materials marketplace',
      'भारत का भरोसेमंद बिल्डिंग सामान बाज़ार',
      'Bharat ka bharosemand samaan bazaar');
  String get bannerTrustVerified => _pick(
      'Verified suppliers', 'जांचे हुए दुकानदार', 'Check kiye dukaan-daar');
  String get bannerTrustDelivery =>
      _pick('On-time delivery', 'समय पर डिलीवरी', 'Samay par delivery');
  String get bannerSemantics => _pick(
      'Splyzo. Building materials from trusted suppliers.',
      'Splyzo। भरोसेमंद दुकानदारों से सामान।',
      'Splyzo. Bharosemand dukaan-daar se samaan.');
  String get heroEyebrow => _pick('Built for your next big thing',
      'आपके अगले बड़े काम के लिए', 'Aapke agle bade kaam ke liye');
  String get heroTitle => _pick('Good materials. Great beginnings.',
      'अच्छा सामान। अच्छी शुरुआत।', 'Achha samaan. Achhi shuruaat.');
  String get heroBody => _pick('Source materials. Build with confidence.',
      'सामान लें। भरोसे से बनाएं।', 'Samaan lo. Bharose se banao.');
  String get heroTrust => _pick(
      'Supplier offers. Clear pricing. Site delivery.',
      'दुकानदार रेट। साफ दाम। साइट डिलीवरी।',
      'Dukaan-daar rate. Saaf daam. Site delivery.');
  String get codTitle =>
      _pick('Cash on delivery', 'डिलीवरी पर कैश', 'Delivery par cash');
  String get codNoCashDue => _pick(
      'No cash due for this supplier',
      'इस दुकानदार को कैश नहीं देना है',
      'Is dukaan-daar ko cash nahi dena hai');
  String codPayAmount(String amount) => _pick(
      'Pay $amount cash when material arrives',
      'सामान आने पर $amount कैश दें',
      'Samaan aane par $amount cash do');
  String codRecordedAmount(String amount) => _pick(
      '$amount cash recorded. Checking is pending.',
      '$amount कैश दर्ज है। जांच बाकी है।',
      '$amount cash darj hai. Check baaki hai.');
  String codVerifiedAmount(String amount) => _pick(
      '$amount cash payment confirmed',
      '$amount कैश पेमेंट पक्का है',
      '$amount cash payment pakka hai');
  String get supportReplyTitle => _pick(
      'Support replied', 'मदद टीम ने जवाब दिया', 'Madad team ne jawab diya');
  String get supportReplyBody => _pick('Support sent you a message.',
      'मदद टीम ने संदेश भेजा है।', 'Madad team ne message bheja hai.');
  String get supportAssignedTitle => _pick('Support is on your case',
      'मदद टीम आपकी समस्या देखेगी', 'Madad team aapki samasya dekhegi');
  String get supportAssignedBody => _pick('We will update you soon.',
      'हम जल्द सूचना देंगे।', 'Hum jald suchna denge.');
  String get supportWorkingTitle => _pick('Support is working on it',
      'मदद टीम काम कर रही है', 'Madad team kaam kar rahi hai');
  String get supportWorkingBody => _pick('Please wait for our reply.',
      'हमारे जवाब का इंतज़ार करें।', 'Hamare jawab ka intezaar karo.');
  String get supportWaitingTitle => _pick('Support needs your reply',
      'मदद टीम को आपका जवाब चाहिए', 'Madad team ko aapka jawab chahiye');
  String get supportWaitingBody => _pick('Open support and reply.',
      'मदद खोलकर जवाब दें।', 'Madad kholkar jawab do.');
  String get supportResolvedTitle => _pick('Support case solved',
      'आपकी समस्या हल हो गई', 'Aapki samasya hal ho gayi');
  String get supportResolvedBody =>
      _pick('Please check the reply.', 'कृपया जवाब देखें।', 'Jawab dekho.');
  String get supportClosedTitle => _pick('Support case closed',
      'मदद का मामला बंद हो गया', 'Madad ka maamla band ho gaya');
  String get supportClosedBody => _pick('This support case is closed.',
      'यह मदद का मामला बंद है।', 'Ye madad ka maamla band hai.');
  String get refundApprovedTitle =>
      _pick('Refund approved', 'रिफंड मंज़ूर है', 'Refund manzoor hai');
  String get refundApprovedBody => _pick(
      'Refund is being sent. Bank time may differ.',
      'रिफंड भेजा जा रहा है। बैंक समय अलग हो सकता है।',
      'Refund bheja ja raha hai. Bank samay alag ho sakta hai.');
  String get refundProcessedTitle =>
      _pick('Refund sent', 'रिफंड भेज दिया', 'Refund bhej diya');
  String get refundProcessedBody => _pick(
      'Bank credit time may differ.',
      'बैंक में पैसे आने का समय अलग हो सकता है।',
      'Bank mein paise aane ka samay alag ho sakta hai.');
  String get refundPendingTitle =>
      _pick('Refund is processing', 'रिफंड चल रहा है', 'Refund chal raha hai');
  String get refundPendingBody => _pick(
      'Please wait for bank credit.',
      'बैंक में पैसे आने का इंतज़ार करें।',
      'Bank mein paise aane ka intezaar karo.');
  String get refundReviewTitle => _pick('Refund needs checking',
      'रिफंड की जांच चाहिए', 'Refund ki check chahiye');
  String get refundReviewBody => _pick('Support will update you.',
      'मदद टीम सूचना देगी।', 'Madad team suchna degi.');
  String get sourcingNewTitle =>
      _pick('Suggestion received', 'सुझाव मिल गया', 'Sujhav mil gaya');
  String get sourcingNewBody => _pick('Our team got your request.',
      'हमारी टीम को आपकी मांग मिली।', 'Hamari team ko aapki maang mili.');
  String get sourcingReviewTitle => _pick('Suggestion is being checked',
      'सुझाव जांचा जा रहा है', 'Sujhav check ho raha hai');
  String get sourcingReviewBody => _pick('Our team is checking it.',
      'हमारी टीम जांच रही है।', 'Hamari team check kar rahi hai.');
  String get sourcingSourcedTitle =>
      _pick('Material found', 'सामान मिल गया', 'Samaan mil gaya');
  String get sourcingSourcedBody => _pick(
      'Open your suggestion to see the material.',
      'सामान देखने के लिए सुझाव खोलें।',
      'Samaan dekhne ke liye sujhav kholo.');
  String get sourcingDeclinedTitle =>
      _pick('Suggestion closed', 'सुझाव बंद हो गया', 'Sujhav band ho gaya');
  String get sourcingDeclinedBody => _pick('We could not find this material.',
      'यह सामान नहीं मिल पाया।', 'Ye samaan nahi mil paya.');
  String get sourcingDuplicateTitle =>
      _pick('Suggestion checked', 'सुझाव जांच लिया', 'Sujhav check kar liya');
  String get sourcingDuplicateBody => _pick(
      'This matches an earlier suggestion.',
      'यह पहले के सुझाव जैसा है।',
      'Ye pehle ke sujhav jaisa hai.');
  String get reorderReplaceTitle =>
      _pick('Replace your cart?', 'टोकरी बदल दें?', 'Tokri badal dein?');
  String get reorderReplaceBody => _pick(
      'Your full cart will be removed. Only this order’s items will stay. Current prices will apply.',
      'पूरी टोकरी हट जाएगी। सिर्फ इस ऑर्डर का सामान रहेगा। आज का रेट लगेगा।',
      'Poori tokri hat jayegi. Sirf is order ka samaan rahega. Aaj ka rate lagega.');
  String get reorderReplaceButton =>
      _pick('Replace cart', 'टोकरी बदलें', 'Tokri badlo');
  String get reorderCartChangedBody => _pick(
      'Your cart changed. Check again before replacing it.',
      'टोकरी बदल गई है। बदलने से पहले फिर देखें।',
      'Tokri badal gayi hai. Badalne se pehle phir dekho.');
  String get gpsConsentSwitch => _pick(
      'Save GPS location with this address',
      'इस पते के साथ GPS लोकेशन सेव करें',
      'Is pate ke saath GPS location save karo');
  String get gpsRecapture =>
      _pick('Take location again', 'लोकेशन फिर लें', 'Location phir lo');
  String get gpsDropWarning => _pick('Saved GPS location will be removed.',
      'सेव GPS लोकेशन हट जाएगी।', 'Save GPS location hat jayegi.');

  // Batch 8: vendor home tiles (were hard-coded English).
  String get manageBusiness => _pick('Manage your business',
      'अपना बिज़नेस संभालें', 'Apna business sambhalein');
  String get manageBusinessHelp => _pick(
      'Each workspace connects to your own authorized supplier account.',
      'हर हिस्सा आपके अपने दुकान खाते से जुड़ा है।',
      'Har hissa aapke apne dukaan account se juda hai.');
  String get fulfillmentQueue => _pick('Fulfillment queue',
      'ऑर्डर तैयार करके भेजें', 'Order taiyaar karke bhejein');
  String get productsPricing =>
      _pick('Products & pricing', 'प्रोडक्ट और रेट', 'Product aur rate');
  String get warehousesStock =>
      _pick('Warehouses & stock', 'गोदाम और स्टॉक', 'Godaam aur stock');
  String get quotesRequests =>
      _pick('Quotes & requests', 'रेट और मांग', 'Rate aur maang');

  /// Short month name in the chosen language (digits stay Latin).
  String monthShort(int month) {
    const en = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    const hi = [
      'जन',
      'फ़र',
      'मार्च',
      'अप्रै',
      'मई',
      'जून',
      'जुला',
      'अग',
      'सित',
      'अक्टू',
      'नव',
      'दिस'
    ];
    const hg = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec'
    ];
    final i = (month - 1).clamp(0, 11);
    return _pick(en[i], hi[i], hg[i]);
  }

  /// Simple localised label for a server status code. Unknown codes never
  /// leak raw English to Hindi/Hinglish users.
  String statusLabel(String status) {
    final code = status.trim().toUpperCase();
    return switch (code) {
      'PENDING' ||
      'PLACED' ||
      'CREATED' ||
      'NEW' =>
        _pick('Waiting', 'इंतज़ार में', 'Intezaar mein'),
      'OPEN' || 'ACTIVE' => _pick('Open', 'खुला है', 'Khula hai'),
      'IN_PROGRESS' ||
      'UNDER_REVIEW' ||
      'PROCESSING' =>
        _pick('Checking', 'जांच चल रही है', 'Check chal rahi hai'),
      'WAITING_CUSTOMER' =>
        _pick('Your reply needed', 'आपका जवाब चाहिए', 'Aapka jawab chahiye'),
      'ACCEPTED' ||
      'APPROVED' ||
      'CONFIRMED' =>
        _pick('Accepted', 'मान लिया', 'Maan liya'),
      'PACKED' => _pick('Packed', 'पैक हो गया', 'Pack ho gaya'),
      'DISPATCHED' || 'SHIPPED' => _pick(
          'Sent for delivery', 'डिलीवरी के लिए भेजा', 'Delivery ke liye bheja'),
      'OUT_FOR_DELIVERY' =>
        _pick('Coming today', 'आज आ रहा है', 'Aaj aa raha hai'),
      'DELIVERED' => _pick('Delivered', 'पहुंच गया', 'Pahunch gaya'),
      'PARTIALLY_DELIVERED' || 'PARTIALLY_FULFILLED' => _pick(
          'Part delivered', 'कुछ सामान पहुंच गया', 'Kuch samaan pahunch gaya'),
      'FULFILLED' ||
      'COMPLETED' ||
      'RESOLVED' ||
      'SUCCEEDED' =>
        _pick('Done', 'हो गया', 'Ho gaya'),
      'CANCELLED' => _pick('Cancelled', 'रद्द हो गया', 'Cancel ho gaya'),
      'REJECTED' ||
      'DECLINED' =>
        _pick('Not accepted', 'मना हो गया', 'Mana ho gaya'),
      'FAILED' => _pick('Failed', 'नहीं हुआ', 'Nahi hua'),
      'CLOSED' => _pick('Closed', 'बंद है', 'Band hai'),
      'ARCHIVED' => _pick('Old', 'पुराना', 'Purana'),
      'DEFAULT' => _pick('Main address', 'मुख्य पता', 'Main pata'),
      'DRAFT' => _pick('Not sent yet', 'अभी नहीं भेजा', 'Abhi nahi bheja'),
      'SUBMITTED' => _pick('Sent', 'भेज दिया', 'Bhej diya'),
      'SOURCED' => _pick('Material found', 'सामान मिल गया', 'Samaan mil gaya'),
      'DUPLICATE' => _pick('Already checked', 'पहले जांचा', 'Pehle check kiya'),
      'CAPTURED' || 'PAID' => _pick('Paid', 'पेमेंट हो गया', 'Payment ho gaya'),
      'COD_DUE' => codTitle,
      'COD_RECORDED_UNVERIFIED' => _pick(
          'Cash checking pending', 'कैश जांच बाकी है', 'Cash check baaki hai'),
      'COD_VERIFIED' =>
        _pick('Cash confirmed', 'कैश पक्का है', 'Cash pakka hai'),
      'AUTHORIZED' => _pick('Payment checking', 'पेमेंट जांच चल रही है',
          'Payment check chal rahi hai'),
      'CAPTURED_NEEDS_REVIEW' ||
      'MANUAL_REVIEW' =>
        _pick('Checking needed', 'जांच चाहिए', 'Check chahiye'),
      'PROCESSED' => _pick('Sent', 'भेज दिया', 'Bhej diya'),
      'REQUESTED' => _pick('Asked', 'मांग भेजी', 'Maang bheji'),
      'RETURNED' => _pick('Returned', 'वापस हो गया', 'Wapas ho gaya'),
      'ON_HOLD' => _pick('On hold', 'रुका है', 'Ruka hai'),
      'EXPIRED' => _pick('Time over', 'समय खत्म', 'Samay khatam'),
      _ => language == SplyzoLanguage.english && code.isNotEmpty
          ? code
              .toLowerCase()
              .split('_')
              .map((w) =>
                  w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
              .join(' ')
          : statusUnknown,
    };
  }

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
        codCancelledDoNotCollect,
        codDisputedCheckFinance,
        viewOffers,
        callNow,
        whatsApp,
        helpSupport,
        supportUnavailable,
        couldNotOpen,
        noUpdatesYet,
        updatesHere,
        markRead,
        readDone,
        viewOrder,
        viewRequest,
        openUpdate,
        timeLeft,
        acceptTimeLeft,
        quoteTimeLeft,
        timeOver,
        today,
        tomorrow,
        deliveryTime,
        waitingSupplier,
        chooseAddressFirst,
        priceAfterAddress,
        deliveryFee,
        minimumOrder,
        addToCart,
        chooseSupplierShort,
        loadingOffers,
        noOffersAvailable,
        moreSuppliers,
        requestBulkQuote,
        chooseSupplierOffer,
        noNearbySupplier,
        gpsTitle,
        gpsBody,
        gpsUse,
        gpsNo,
        gpsSaved,
        gpsRemove,
        gpsWeak,
        customerContact,
        supplierContact,
        supplierNumberAfterAccept,
        payOnline,
        paymentMethod,
        materials,
        shopByCategory,
        exploreMaterials,
        seeAll,
        bulkQuote,
        myAddresses,
        projectsSites,
        bulkQuotes,
        mySuggestions,
        savedOffers,
        returnPolicy,
        privacyPolicy,
        signIn,
        createAccount,
        yourOrders,
        reviewOrder,
        deliveryAddress,
        checkPrice,
        placeOrder,
        orderHelp,
        newOrderAlert,
        loading,
        supplierAppTitle,
        brandTagline,
        checkingAccountAccess,
        retryConnection,
        secureSetupTitle,
        secureSetupBody,
        retrySetup,
        verifyingAccountTitle,
        verifyingAccountBody,
        cancelReturnWelcome,
        welcomeSupplierTitle,
        welcomeSupplierBody,
        accountReadyTitle,
        accountReadyBody,
        accessDeniedTitle,
        accessDeniedBody,
        sessionExpiredTitle,
        sessionExpiredBody,
        cannotVerifyTitle,
        cannotVerifyBody,
        connectionSetupTitle,
        connectionSetupBody,
        accessUnavailableTitle,
        accessUnavailableBody,
        signInMyAccount,
        createNewAccount,
        openSupplierApplications,
        recheckApproval,
        signOutChangeAccount,
        retryVerification,
        signOutBackWelcome,
        signedInAs,
        connectingSecurely,
        secureSupplierWorkspace,
        chooseSupplierTitle,
        chooseSupplierBody,
        supplierLabel,
        roleLabel,
        supplierNamesNote,
        loadEarlierUpdates,
        payPendingTitle,
        payPendingBody,
        orderCancelledTitle,
        orderCancelledBody,
        orderExpiredTitle,
        orderExpiredBody,
        paymentDoneTitle,
        paymentDoneBody,
        codSelectedBody,
        supplierAcceptedTitle,
        supplierAcceptedBody,
        supplierRejectedTitle,
        supplierRejectedBody,
        deliveryConfirmedTitle,
        deliveryConfirmedBody,
        deliveryCancelledTitle,
        deliveryCancelledBody,
        supplierOrderCancelledTitle,
        supplierOrderCancelledBody,
        cannotReorderTitle,
        ok,
        addMaterialsTitle,
        goBack,
        addAll,
        keepGps,
        gpsRemovedAddressChanged,
        hourUnit,
        minuteUnit,
        secondUnit,
        statusSuffix,
        statusUnknown,
        viewSupport,
        viewSuggestion,
        continueCheckout,
        loadMore,
        moreListItemsExist,
        retry,
        bannerTitle,
        bannerTitleAuth,
        bannerTrustVerified,
        bannerTrustDelivery,
        bannerSemantics,
        heroEyebrow,
        heroTitle,
        heroBody,
        heroTrust,
        codTitle,
        codNoCashDue,
        supportReplyTitle,
        supportReplyBody,
        supportAssignedTitle,
        supportAssignedBody,
        supportWorkingTitle,
        supportWorkingBody,
        supportWaitingTitle,
        supportWaitingBody,
        supportResolvedTitle,
        supportResolvedBody,
        supportClosedTitle,
        supportClosedBody,
        refundApprovedTitle,
        refundApprovedBody,
        refundProcessedTitle,
        refundProcessedBody,
        refundPendingTitle,
        refundPendingBody,
        refundReviewTitle,
        refundReviewBody,
        sourcingNewTitle,
        sourcingNewBody,
        sourcingReviewTitle,
        sourcingReviewBody,
        sourcingSourcedTitle,
        sourcingSourcedBody,
        sourcingDeclinedTitle,
        sourcingDeclinedBody,
        sourcingDuplicateTitle,
        sourcingDuplicateBody,
        reorderReplaceTitle,
        reorderReplaceBody,
        reorderReplaceButton,
        reorderCartChangedBody,
        gpsConsentSwitch,
        gpsRecapture,
        gpsDropWarning,
        manageBusiness,
        manageBusinessHelp,
        fulfillmentQueue,
        productsPricing,
        warehousesStock,
        quotesRequests,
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
