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

  String get cartPriceCouldNotBeReadRefresh => _pick('A cart price could not be read. Refresh your cart before checkout.', 'कार्ट की कीमत नहीं पढ़ी जा सकी। पेमेंट से पहले कार्ट फिर देखें।', 'Cart ki keemat nahi padhi ja saki. Payment se pehle cart phir dekhein.');
  String get cartQuantityCouldNotBeReadRefresh => _pick('A cart quantity could not be read. Refresh your cart.', 'कार्ट की मात्रा नहीं पढ़ी जा सकी। कार्ट फिर देखें।', 'Cart ki matra nahi padhi ja saki. Cart phir dekhein.');
  String get newerListingVersionExistsCloseAndRefresh => _pick('A newer listing version exists. Close and refresh before editing pricing.', 'नया लिस्टिंग वर्शन है। कीमत बदलने से पहले बंद करके फिर देखें।', 'Naya listing version hai. Keemat badalne se pehle band karke phir dekhein.');
  String get newerVersionExistsCloseAndRefreshListing => _pick('A newer version exists. Close and refresh the listing before submitting.', 'नया वर्शन है। जमा करने से पहले लिस्टिंग बंद करके फिर देखें।', 'Naya version hai. Jama karne se pehle listing band karke phir dekhein.');
  String get selectedDealCouldNotBeVerifiedOpen => _pick('A selected deal could not be verified. Open deals again.', 'चुनी हुई डील जांची नहीं जा सकी। डील फिर खोलें।', 'Chuni hui deal check nahi ho saki. Deal phir kholein.');
  String get acceptSupplierOrder => _pick('Accept supplier order?', 'सप्लायर ऑर्डर स्वीकार करें?', 'Supplier order accept karein?');
  String get accessIsHiddenHereNativeSignOut => _pick('Access is hidden here. Native sign-out could not be confirmed; retry or close the app.', 'यहां एक्सेस छिपा दिया गया है। लॉग आउट की पुष्टि नहीं हुई; फिर कोशिश करें या ऐप बंद करें।', 'Yahan access chhupa diya gaya hai. Log out confirm nahi hua; phir try karein ya app band karein.');
  String get actionNotConfirmedRefreshBeforeRetrying => _pick('Action not confirmed. Refresh before retrying.', 'काम की पुष्टि नहीं हुई। फिर कोशिश से पहले पेज फिर देखें।', 'Kaam confirm nahi hua. Phir try se pehle page refresh karein.');
  String get actionWasNotConfirmedRefreshServerRecords => _pick('Action was not confirmed. Refresh the server records.', 'काम पक्का नहीं हुआ। सर्वर रिकॉर्ड फिर देखें।', 'Kaam pakka nahi hua. Server record phir dekhein.');
  String get addMaterialsSelectAddressAndInviteSuppliers => _pick('Add materials, select an address and invite suppliers.', 'मैटेरियल जोड़ें, पता चुनें और सप्लायर बुलाएं।', 'Material jodein, pata chunein aur supplier bulayein.');
  String get afterAddingWarehouseTurnItOnBefore => _pick('After adding a warehouse, turn it on before adding stock.', 'गोदाम जोड़ने के बाद, स्टॉक डालने से पहले उसे चालू करें।', 'Godam jodne ke baad, stock daalne se pehle use chalu karein.');
  String get anyUnpaidProvisionalOrderWillBeCancelled => _pick('Any unpaid provisional order will be cancelled. A funded order cannot be reopened. You will need to accept the revised quotation again.', 'बिना पेमेंट वाला अस्थायी ऑर्डर रद्द हो जाएगा। पेमेंट वाला ऑर्डर फिर नहीं खुल सकता। बदला हुआ रेट आपको फिर स्वीकार करना होगा।', 'Bina payment wala asthayi order cancel ho jayega. Payment wala order phir nahi khul sakta. Badla hua rate aapko phir accept karna hoga.');
  String get areaSettingsChangedRefreshAndTryAgain => _pick('Area settings changed. Refresh and try again.', 'इलाका सेटिंग बदल गई। फिर देखकर कोशिश करें।', 'Ilaaka setting badal gayi. Phir dekhkar try karein.');
  String get askBackendToIssue => _pick('Ask backend to issue', 'सर्वर से जारी करने को कहें', 'Server se jaari karne ko kahein');
  String get askCustomerToIssueFreshOtpFrom => _pick('Ask the customer to issue a fresh OTP from their own order. Never generate it here. OTP expires after five minutes.', 'ग्राहक से अपने ऑर्डर से नया OTP बनाने को कहें। यहां कभी OTP न बनाएं। OTP पांच मिनट में खत्म हो जाता है।', 'Customer se apne order se naya OTP banane ko kahein. Yahan kabhi OTP na banayein. OTP paanch minute mein khatam ho jata hai.');
  String get availabilityAndDeliveryPromises => _pick('Availability and delivery promises', 'उपलब्धता और डिलीवरी के वादे', 'Uplabdhata aur delivery ke vaade');
  String get backToMore => _pick('Back to More', 'और पर वापस जाएं', 'Aur par wapas jayein');
  String get backendRejectedTransitionPaymentCodSelectionCommitted => _pick('Backend rejected the transition. Payment, COD selection, committed stock or order status may have changed.', 'सर्वर ने यह बदलाव नहीं माना। पेमेंट, COD चुनाव, रखा स्टॉक या ऑर्डर की स्थिति बदल गई होगी।', 'Server ne ye badlav nahi mana. Payment, COD chunav, rakha stock ya order ki sthiti badal gayi hogi.');
  String get backendStateConflictPaymentTaxRegistrationOr => _pick('Backend state conflict. Payment, tax registration or return approval may be incomplete.', 'सर्वर स्थिति टकरा रही है। पेमेंट, टैक्स रजिस्ट्रेशन या वापसी मंज़ूरी अधूरी होगी।', 'Server sthiti takra rahi hai. Payment, tax registration ya wapsi manzoori adhoori hogi.');
  String get cancelShipment => _pick('Cancel shipment?', 'शिपमेंट रद्द करें?', 'Shipment cancel karein?');
  String get cancellingReleasesAllocatedWarehouseStockBackTo => _pick('Cancelling releases the allocated warehouse stock back to inventory. ', 'रद्द करने से रखा हुआ गोदाम स्टॉक वापस इन्वेंटरी में चला जाएगा।', 'Cancel karne se rakha hua godam stock wapas inventory mein chala jayega.');
  String get cannotReachSplyzoPreviousListingDataHas => _pick('Cannot reach Splyzo. Previous listing data has been hidden.', 'Splyzo तक नहीं पहुंच सके। पिछली लिस्टिंग जानकारी छिपा दी गई है।', 'Splyzo tak nahi pahunch sake. Pichhli listing jaankari chhupa di gayi hai.');
  String get cannotSubmitThisListingVerifyProductAnd => _pick('Cannot submit this listing. Verify the product and try again.', 'यह लिस्टिंग जमा नहीं हो सकती। प्रोडक्ट जांचकर फिर कोशिश करें।', 'Ye listing jama nahi ho sakti. Product check karke phir try karein.');
  String get checkAndAcceptCurrentDeliveryWindows => _pick('Check and accept the current delivery windows.', 'मौजूदा डिलीवरी समय देखें और स्वीकार करें।', 'Maujuda delivery samay dekhein aur accept karein.');
  String get checkExactQuantityAndPriceValues => _pick('Check exact quantity and price values: ', 'सही मात्रा और कीमत जांचें: ', 'Sahi matra aur keemat check karein:');
  String get checkExactRupeeAmountsAndSelectedArea => _pick('Check exact rupee amounts and selected area.', 'सही रुपये रकम और चुना इलाका जांचें।', 'Sahi rupaye rakam aur chuna ilaaka check karein.');
  String get checkStockChange => _pick('Check stock change', 'स्टॉक बदलाव जांचें', 'Stock badlav check karein');
  String get checkExactQuantityWarehouseAndFormDetails => _pick('Check the exact quantity, warehouse and form details.', 'सही मात्रा, गोदाम और फॉर्म की जानकारी जांचें।', 'Sahi matra, godam aur form ki jaankari check karein.');
  String get checkHighlightedFieldsIncludingPrice => _pick('Check the highlighted fields, including price.', 'निशान वाले खाने जांचें, कीमत समेत।', 'Nishan wale khane check karein, keemat samet.');
  String get checkHighlightedFieldsIncludingProductDetailsAnd => _pick('Check the highlighted fields, including product details and price.', 'निशान वाले खाने जांचें, प्रोडक्ट जानकारी और कीमत समेत।', 'Nishan wale khane check karein, product jaankari aur keemat samet.');
  String get checkHighlightedFields => _pick('Check the highlighted fields.', 'निशान वाले खाने जांचें।', 'Nishan wale khane check karein.');
  String get checkMaterialsAndConfirmActualAcceptedQuantities => _pick('Check the materials and confirm the actual accepted quantities and rejection reasons before sharing this code. All rejected means failed handover, not delivery.', 'यह कोड देने से पहले मैटेरियल जांचें और असली स्वीकार मात्रा व रिजेक्ट कारण पक्का करें। सब रिजेक्ट मतलब हैंडओवर फेल, डिलीवरी नहीं।', 'Ye code dene se pehle material check karein aur asli accept matra va reject kaaran pakka karein. Sab reject matlab handover fail, delivery nahi.');
  String get checkPriceGstAndOrderQuantities => _pick('Check the price, GST, and order quantities.', 'कीमत, GST और ऑर्डर मात्रा जांचें।', 'Keemat, GST aur order matra check karein.');
  String get checkReceiptReferenceAndEnteredDetails => _pick('Check the receipt reference and entered details.', 'रसीद संदर्भ और लिखी जानकारी जांचें।', 'Raseed sandarbh aur likhi jaankari check karein.');
  String get checkRejectionReasonAndTryAgain => _pick('Check the rejection reason and try again.', 'रिजेक्ट का कारण जांचें और फिर कोशिश करें।', 'Reject ka kaaran check karein aur phir try karein.');
  String get checkTimeWindowsDatesQuantitiesAndDelivery => _pick('Check time windows, dates, quantities and delivery ranges.', 'समय, तारीख, मात्रा और डिलीवरी रेंज जांचें।', 'Samay, tareekh, matra aur delivery range check karein.');
  String get checkYourPreviousOrderBeforePlacingAnother => _pick('Check your previous order before placing another.', 'दूसरा ऑर्डर देने से पहले पिछला ऑर्डर जांचें।', 'Doosra order dene se pehle pichhla order check karein.');
  String get checkingYourSignInYourUnsavedChanges => _pick('Checking your sign-in. Your unsaved changes are kept here.', 'आपका लॉगिन जांचा जा रहा है। आपके बिना सेव बदलाव यहीं रखे हैं।', 'Aapka login check ho raha hai. Aapke bina save badlav yahin rakhe hain.');
  String get checkoutCouldNotBeVerifiedCheckLatest => _pick('Checkout could not be verified. Check the latest price.', 'चेकआउट जांचा नहीं जा सका। ताज़ा कीमत देखें।', 'Checkout check nahi ho saka. Taaza keemat dekhein.');
  String get checkoutIsTemporarilyUnavailableYourCartIs => _pick('Checkout is temporarily unavailable. Your cart is saved.', 'चेकआउट कुछ समय के लिए बंद है। आपका कार्ट सेव है।', 'Checkout kuch samay ke liye band hai. Aapka cart save hai.');
  String get chooseJpegPngOrPdf => _pick('Choose a JPEG, PNG or PDF.', 'JPEG, PNG या PDF चुनें।', 'JPEG, PNG ya PDF chunein.');
  String get chooseCategorySuchAsCementOrSteel => _pick('Choose a category, such as cement or steel.', 'कैटेगरी चुनें, जैसे सीमेंट या स्टील।', 'Category chunein, jaise cement ya steel.');
  String get chooseFileSmallerThan10Mib => _pick('Choose a file smaller than 10 MiB.', '10 MiB से छोटी फाइल चुनें।', '10 MiB se chhoti file chunein.');
  String get chooseFileUpTo10Mb => _pick('Choose a file up to 10 MB.', '10 MB तक की फाइल चुनें।', '10 MB tak ki file chunein.');
  String get chooseProductAndCorrectWarehouseS => _pick('Choose a product and the correct warehouse(s).', 'प्रोडक्ट और सही गोदाम चुनें।', 'Product aur sahi godam chunein.');
  String get chooseValidPdfJpegOrPngUp => _pick('Choose a valid PDF, JPEG or PNG up to 10 MB.', '10 MB तक की सही PDF, JPEG या PNG चुनें।', '10 MB tak ki sahi PDF, JPEG ya PNG chunein.');
  String get chooseUnreviewedDeliveredSupplierOrder => _pick('Choose an unreviewed delivered supplier order.', 'ऐसा डिलीवर हुआ सप्लायर ऑर्डर चुनें जिसकी राय बाकी है।', 'Aisa deliver hua supplier order chunein jiski raay baaki hai.');
  String get chooseMaterialsAndExplainIssueInAt => _pick('Choose materials and explain the issue in at least 12 characters.', 'मैटेरियल चुनें और समस्या कम से कम 12 अक्षरों में बताएं।', 'Material chunein aur samasya kam se kam 12 aksharon mein batayein.');
  String get chooseNonOverlappingShopHoursWithClosing => _pick('Choose non-overlapping shop hours with closing after opening.', 'दुकान का समय ऐसा चुनें जो आपस में न टकराए और बंद होने का समय खुलने के बाद हो।', 'Dukaan ka samay aisa chunein jo aapas mein na takraye aur band hone ka samay khulne ke baad ho.');
  String get chooseYourDeliveryAddressFirstThenReorder => _pick('Choose your delivery address first, then reorder.', 'पहले डिलीवरी पता चुनें, फिर दोबारा ऑर्डर करें।', 'Pehle delivery pata chunein, phir dobara order karein.');
  String get clerkCouldNotConnectCheckYourInternet => _pick('Clerk could not connect. Check your internet connection, then tap Sign in, Create account or Retry connection.', 'Clerk जुड़ नहीं सका। इंटरनेट जांचें, फिर लॉगिन, अकाउंट बनाएं या फिर जोड़ें दबाएं।', 'Clerk jud nahi saka. Internet check karein, phir login, account banayein ya phir jodein dabayein.');
  String get clerkReturnedIncompleteAccountSession => _pick('Clerk returned an incomplete account session.', 'Clerk ने अधूरा अकाउंट सेशन दिया।', 'Clerk ne adhoora account session diya.');
  String get clerkSessionExpired => _pick('Clerk session expired.', 'Clerk सेशन खत्म हो गया।', 'Clerk session khatam ho gaya.');
  String get clerkSessionExpiredSignInToContinue => _pick('Clerk session expired. Sign in to continue.', 'Clerk सेशन खत्म हो गया। आगे बढ़ने के लिए लॉगिन करें।', 'Clerk session khatam ho gaya. Aage badhne ke liye login karein.');
  String get clerkSignInCouldNotOpenCheck => _pick('Clerk sign-in could not open. Check your internet connection and try again.', 'Clerk लॉगिन खुल नहीं सका। इंटरनेट जांचें और फिर कोशिश करें।', 'Clerk login khul nahi saka. Internet check karein aur phir try karein.');
  String get configureTrustedHttpsApiOrigin => _pick('Configure a trusted HTTPS API origin.', 'भरोसेमंद HTTPS API पता सेट करें।', 'Bharosemand HTTPS API pata set karein.');
  String get confirm => _pick('Confirm', 'पक्का करें', 'Pakka karein');
  String get confirmAcceptance => _pick('Confirm acceptance', 'स्वीकार पक्का करें', 'Accept pakka karein');
  String get confirmCancel => _pick('Confirm cancel', 'रद्द करना पक्का करें', 'Cancel pakka karein');
  String get confirmDelivery => _pick('Confirm delivery', 'डिलीवरी पक्का करें', 'Delivery pakka karein');
  String get confirmDeliveryWindow => _pick('Confirm delivery window?', 'डिलीवरी समय पक्का करें?', 'Delivery samay pakka karein?');
  String get confirmReturnedGoods => _pick('Confirm returned goods', 'वापस आया सामान पक्का करें', 'Wapas aaya samaan pakka karein');
  String get continueLabel => _pick('Continue', 'आगे बढ़ें', 'Aage badhein');
  String get couldNotConfirmSubmissionReturnToApplications => _pick('Could not confirm submission. Return to applications and refresh before retrying.', 'जमा होने की पुष्टि नहीं हुई। अर्ज़ियों पर वापस जाकर फिर देखें, फिर कोशिश करें।', 'Jama hone ki pushti nahi hui. Arziyon par wapas jaakar phir dekhein, phir try karein.');
  String get couldNotConfirmOrderDecisionRefreshQueue => _pick('Could not confirm the order decision. Refresh the queue.', 'ऑर्डर फैसले की पुष्टि नहीं हुई। सूची फिर देखें।', 'Order faisle ki pushti nahi hui. List phir dekhein.');
  String get couldNotConfirmSavedAddress => _pick('Could not confirm the saved address.', 'सेव पता पक्का नहीं हो सका।', 'Save pata pakka nahi ho saka.');
  String get couldNotFindIndianDeliveryAddressSearch => _pick('Could not find an Indian delivery address. Search manually.', 'भारत का डिलीवरी पता नहीं मिला। खुद खोजें।', 'Bharat ka delivery pata nahi mila. Khud khojein.');
  String get couldNotLoadAllRecordsPleaseRetry => _pick('Could not load all records. Please retry.', 'सारे रिकॉर्ड लोड नहीं हुए। फिर कोशिश करें।', 'Saare record load nahi hue. Phir try karein.');
  String get couldNotLoadAllSitesTryAgain => _pick('Could not load all sites. Try again.', 'सारी साइट लोड नहीं हुईं। फिर कोशिश करें।', 'Saari site load nahi huin. Phir try karein.');
  String get couldNotLoadApprovedProductsRetry => _pick('Could not load approved products. Retry.', 'मंज़ूर प्रोडक्ट लोड नहीं हुए। फिर कोशिश करें।', 'Manzoor product load nahi hue. Phir try karein.');
  String get couldNotLoadStockTryAgain => _pick('Could not load stock. Try again.', 'स्टॉक लोड नहीं हुआ। फिर कोशिश करें।', 'Stock load nahi hua. Phir try karein.');
  String get couldNotLoadSupplierApplicationsPleaseRetry => _pick('Could not load supplier applications. Please retry.', 'सप्लायर अर्ज़ियां लोड नहीं हुईं। फिर कोशिश करें।', 'Supplier arziyaan load nahi huin. Phir try karein.');
  String get couldNotLoadYourDeliveryAreasTry => _pick('Could not load your delivery areas. Try again.', 'आपके डिलीवरी इलाके लोड नहीं हुए। फिर कोशिश करें।', 'Aapke delivery ilaake load nahi hue. Phir try karein.');
  String get couldNotOpenFilePickerTryAgain => _pick('Could not open the file picker. Try again.', 'फाइल चुनने वाला खुल नहीं सका। फिर कोशिश करें।', 'File chunne wala khul nahi saka. Phir try karein.');
  String get couldNotRefreshBusinessDataCheckYour => _pick('Could not refresh business data. Check your connection and retry.', 'बिज़नेस जानकारी ताज़ा नहीं हुई। कनेक्शन जांचकर फिर कोशिश करें।', 'Business jaankari taaza nahi hui. Connection check karke phir try karein.');
  String get couldNotRestoreSavedCheckoutSelectionsReview => _pick('Could not restore saved checkout selections. Review your orders and discounts before paying.', 'सेव चेकआउट चुनाव वापस नहीं आए। पेमेंट से पहले ऑर्डर और छूट जांचें।', 'Save checkout chunav wapas nahi aaye. Payment se pehle order aur chhoot check karein.');
  String get couldNotSaveOrderRecoveryDetailsCheck => _pick('Could not save order recovery details. Check your device storage and try again.', 'ऑर्डर रिकवरी जानकारी सेव नहीं हुई। डिवाइस स्टोरेज जांचकर फिर कोशिश करें।', 'Order recovery jaankari save nahi hui. Device storage check karke phir try karein.');
  String get couldNotUploadThisDocumentPleaseRetry => _pick('Could not upload this document. Please retry or contact support.', 'यह दस्तावेज़ अपलोड नहीं हुआ। फिर कोशिश करें या सपोर्ट से बात करें।', 'Ye dastavez upload nahi hua. Phir try karein ya support se baat karein.');
  String get couldNotVerifyAccessYourUnsavedChanges => _pick('Could not verify access. Your unsaved changes are kept here.', 'एक्सेस जांचा नहीं जा सका। आपके बिना सेव बदलाव यहीं रखे हैं।', 'Access check nahi ho saka. Aapke bina save badlav yahin rakhe hain.');
  String get couldNotVerifyAvailabilityRevisions => _pick('Could not verify availability revisions.', 'उपलब्धता बदलाव जांचे नहीं जा सके।', 'Uplabdhata badlav check nahi ho sake.');
  String get couldNotVerifyInvitationsPreviouslyLoadedRfqs => _pick('Could not verify invitations. Previously loaded RFQs are hidden.', 'बुलावे जांचे नहीं जा सके। पहले लोड RFQ छिपाए गए हैं।', 'Bulaave check nahi ho sake. Pehle load RFQ chhupaye gaye hain.');
  String get couldNotVerifyLiveShipmentsStaleData => _pick('Could not verify live shipments. Stale data is hidden.', 'लाइव शिपमेंट जांचे नहीं जा सके। पुरानी जानकारी छिपाई गई है।', 'Live shipment check nahi ho sake. Puraani jaankari chhupayi gayi hai.');
  String get couldNotVerifySubmissionResponse => _pick('Could not verify submission response.', 'जमा जवाब जांचा नहीं जा सका।', 'Jama jawab check nahi ho saka.');
  String get couldNotVerifySuggestionRetrySameRequest => _pick('Could not verify suggestion. Retry the same request.', 'सुझाव जांचा नहीं जा सका। वही मांग फिर भेजें।', 'Sujhav check nahi ho saka. Wahi maang phir bhejein.');
  String get couldNotVerifyConversation => _pick('Could not verify the conversation.', 'बातचीत जांची नहीं जा सकी।', 'Batcheet check nahi ho saki.');
  String get couldNotVerifyThisCheckoutPleaseCheck => _pick('Could not verify this checkout. Please check your cart.', 'यह चेकआउट जांचा नहीं जा सका। अपना कार्ट जांचें।', 'Ye checkout check nahi ho saka. Apna cart check karein.');
  String get couldNotVerifyThisSupplierPleaseRetry => _pick('Could not verify this supplier. Please retry.', 'यह सप्लायर जांचा नहीं जा सका। फिर कोशिश करें।', 'Ye supplier check nahi ho saka. Phir try karein.');
  String get couldNotVerifyYourSupplierAccountPlease => _pick('Could not verify your supplier account. Please retry.', 'आपका सप्लायर अकाउंट जांचा नहीं जा सका। फिर कोशिश करें।', 'Aapka supplier account check nahi ho saka. Phir try karein.');
  String get couldnTUpdateYourCartTryAgain => _pick('Couldn’t update your cart. Try again.', 'कार्ट अपडेट नहीं हुआ। फिर कोशिश करें।', 'Cart update nahi hua. Phir try karein.');
  String get customerDeliveryOtp => _pick('Customer delivery OTP', 'ग्राहक का डिलीवरी OTP', 'Customer ka delivery OTP');
  String get customerDeliveryRequests => _pick('Customer delivery requests', 'ग्राहक डिलीवरी मांगें', 'Customer delivery maangein');
  String get deliveryAddressChangedPleaseCheckAgain => _pick('Delivery address changed. Please check again.', 'डिलीवरी पता बदल गया। फिर जांचें।', 'Delivery pata badal gaya. Phir check karein.');
  String get deliveryAddressOrAccountChangedOpenDeals => _pick('Delivery address or account changed. Open deals again.', 'डिलीवरी पता या अकाउंट बदल गया। डील फिर खोलें।', 'Delivery pata ya account badal gaya. Deal phir kholein.');
  String get deliveryConfirmationCouldNotBeVerifiedCheck => _pick('Delivery confirmation could not be verified. Check the latest windows.', 'डिलीवरी पुष्टि जांची नहीं जा सकी। ताज़ा समय देखें।', 'Delivery pushti check nahi ho saki. Taaza samay dekhein.');
  String get deliverySiteSelected => _pick('Delivery site selected', 'डिलीवरी साइट चुन ली गई', 'Delivery site chun li gayi');
  String get deliveryUpdateWasNotConfirmedCheckLatest => _pick('Delivery update was not confirmed. Check the latest request before trying again.', 'डिलीवरी अपडेट पक्का नहीं हुआ। फिर कोशिश से पहले ताज़ा मांग जांचें।', 'Delivery update pakka nahi hua. Phir try se pehle taaza maang check karein.');
  String get discard => _pick('Discard', 'छोड़ दें', 'Chhod dein');
  String get discardRegistration => _pick('Discard registration?', 'रजिस्ट्रेशन छोड़ दें?', 'Registration chhod dein?');
  String get documentUploadIsTemporarilyUnavailable => _pick('Document upload is temporarily unavailable.', 'दस्तावेज़ अपलोड कुछ समय के लिए बंद है।', 'Dastavez upload kuch samay ke liye band hai.');
  String get done => _pick('Done', 'हो गया', 'Ho gaya');
  String get enterMessage => _pick('Enter a message.', 'संदेश लिखें।', 'Sandesh likhein.');
  String get enterProjectName => _pick('Enter a project name.', 'प्रोजेक्ट नाम लिखें।', 'Project naam likhein.');
  String get enterSiteNameChooseAvailableAddressAnd => _pick('Enter a site name, choose an available address and review its project.', 'साइट नाम लिखें, उपलब्ध पता चुनें और उसका प्रोजेक्ट जांचें।', 'Site naam likhein, uplabdh pata chunein aur uska project check karein.');
  String get enterValidQuantityGreaterThanZeroFor => _pick('Enter a valid quantity greater than zero for every selected product, no more than ordered.', 'हर चुने प्रोडक्ट के लिए शून्य से बड़ी सही मात्रा लिखें, ऑर्डर से ज़्यादा नहीं।', 'Har chune product ke liye shunya se badi sahi matra likhein, order se zyada nahi.');
  String get enterVehicleClassExactAmountsAndPositive => _pick('Enter a vehicle class, exact amounts and positive capacities.', 'वाहन प्रकार, सही रकम और सकारात्मक क्षमता लिखें।', 'Vaahan prakar, sahi rakam aur sakaratmak kshamata likhein.');
  String get enterCumulativeQuantitiesActuallyReceivedIncludingZero => _pick('Enter cumulative quantities actually received, including zero for missing goods, and their condition. This never issues a refund or restocks materials.', 'असल में मिली कुल मात्रा लिखें, गायब सामान के लिए शून्य समेत, और उनकी हालत। इससे कभी रिफंड नहीं मिलता और मैटेरियल स्टॉक में वापस नहीं जाता।', 'Asal mein mili kul matra likhein, gayab samaan ke liye shunya samet, aur unki haalat. Isse kabhi refund nahi milta aur material stock mein wapas nahi jata.');
  String get enterProductYouHaveInYourWarehouse => _pick('Enter the product you have in your warehouse.', 'वह प्रोडक्ट लिखें जो आपके गोदाम में है।', 'Wah product likhein jo aapke godam mein hai.');
  String get enterQuantityActuallyAcceptedForEachMaterial => _pick('Enter the quantity actually accepted for each material. If all quantities are zero, this records a failed handover and opens a support review, not a delivery.', 'हर मैटेरियल की असली स्वीकार मात्रा लिखें। अगर सब मात्रा शून्य है, तो यह फेल हैंडओवर दर्ज होगा और सपोर्ट जांच खुलेगी, डिलीवरी नहीं।', 'Har material ki asli accept matra likhein. Agar sab matra shunya hai, to ye fail handover darj hoga aur support jaanch khulegi, delivery nahi.');
  String get enterValidExactUnitPricesGstPercentages => _pick('Enter valid, exact unit prices, GST percentages and freight.', 'सही यूनिट कीमत, GST प्रतिशत और भाड़ा लिखें।', 'Sahi unit keemat, GST pratishat aur bhada likhein.');
  String get existingApprovedPromisesStayInEffectUntil => _pick('Existing approved promises stay in effect until a new revision is approved.', 'मौजूदा मंज़ूर वादे तब तक लागू रहेंगे जब तक नया बदलाव मंज़ूर न हो।', 'Maujuda manzoor vaade tab tak laagu rahenge jab tak naya badlav manzoor na ho.');
  String get financeRecordsCouldNotBeVerifiedOld => _pick('Finance records could not be verified. Old data is hidden.', 'फाइनेंस रिकॉर्ड जांचे नहीं जा सके। पुरानी जानकारी छिपाई गई है।', 'Finance record check nahi ho sake. Puraani jaankari chhupayi gayi hai.');
  String get goodsPhysicallyReceived => _pick('Goods physically received', 'सामान असल में मिल गया', 'Samaan asal mein mil gaya');
  String get invalidRequest => _pick('Invalid request.', 'गलत मांग।', 'Galat maang.');
  String get issueGstDocument => _pick('Issue GST document?', 'GST दस्तावेज़ जारी करें?', 'GST dastavez jaari karein?');
  String get issueFullReturnGstCreditNote => _pick('Issue full-return GST credit note?', 'पूरी वापसी का GST क्रेडिट नोट जारी करें?', 'Poori wapsi ka GST credit note jaari karein?');
  String get issueServerCalculatedDocument => _pick('Issue server-calculated document', 'सर्वर हिसाब वाला दस्तावेज़ जारी करें', 'Server hisaab wala dastavez jaari karein');
  String get keepEditing => _pick('Keep editing', 'बदलाव जारी रखें', 'Badlav jaari rakhein');
  String get keepRejectedGoodsSeparateFromSellableStock => _pick('Keep rejected goods separate from sellable stock. Await explicit Support disposition.', 'रिजेक्ट सामान बिकने वाले स्टॉक से अलग रखें। सपोर्ट के साफ फैसले का इंतज़ार करें।', 'Reject samaan bikne wale stock se alag rakhein. Support ke saaf faisle ka intezaar karein.');
  String get leave => _pick('Leave', 'छोड़कर जाएं', 'Chhodkar jayein');
  String get leaveUnconfirmedSubmission => _pick('Leave unconfirmed submission?', 'बिना पुष्टि जमा छोड़ दें?', 'Bina pushti jama chhod dein?');
  String get listingSavedCheckItsApprovalStatus => _pick('Listing saved. Check its approval status.', 'लिस्टिंग सेव हो गई। इसकी मंज़ूरी स्थिति जांचें।', 'Listing save ho gayi. Iski manzoori sthiti check karein.');
  String get locationPermissionIsUnavailableYouCanSearch => _pick('Location permission is unavailable. You can search manually.', 'लोकेशन अनुमति नहीं मिली। आप खुद खोज सकते हैं।', 'Location anumati nahi mili. Aap khud khoj sakte hain.');
  String get materialDetailsCouldNotBeVerified => _pick('Material details could not be verified.', 'मैटेरियल जानकारी जांची नहीं जा सकी।', 'Material jaankari check nahi ho saki.');
  String get minimumOrderAmount => _pick('Minimum order amount', 'न्यूनतम ऑर्डर रकम', 'Nayuntam order rakam');
  String get networkOutcomeIsUncertainRefreshCoverageBefore => _pick('Network outcome is uncertain. Refresh coverage before retrying.', 'नेटवर्क परिणाम पक्का नहीं है। फिर कोशिश से पहले कवरेज फिर देखें।', 'Network parinaam pakka nahi hai. Phir try se pehle coverage phir dekhein.');
  String get newWarehouse => _pick('New warehouse', 'नया गोदाम', 'Naya godam');
  String get noActivePaymentWindowWasFoundRefresh => _pick('No active payment window was found. Refresh this order for its latest status.', 'कोई चालू पेमेंट विंडो नहीं मिली। ताज़ा स्थिति के लिए यह ऑर्डर फिर देखें।', 'Koi chalu payment window nahi mili. Taaza sthiti ke liye ye order phir dekhein.');
  String get noActiveWarehouseFoundPleaseActivateWarehouse => _pick('No active warehouse found. Please activate a warehouse in the Stock tab first.', 'कोई चालू गोदाम नहीं मिला। पहले स्टॉक टैब में गोदाम चालू करें।', 'Koi chalu godam nahi mila. Pehle Stock tab mein godam chalu karein.');
  String get noOrderWasPlacedReviewNewPrice => _pick('No order was placed. Review a new price and delivery confirmation.', 'कोई ऑर्डर नहीं दिया गया। नई कीमत और डिलीवरी पुष्टि जांचें।', 'Koi order nahi diya gaya. Nayi keemat aur delivery pushti check karein.');
  String get noSupplierOffersAreAvailableToInvite => _pick('No supplier offers are available to invite for this material yet.', 'इस मैटेरियल के लिए बुलाने को अभी कोई सप्लायर ऑफर नहीं है।', 'Is material ke liye bulane ko abhi koi supplier offer nahi hai.');
  String get oneOrMoreDetailsAreInvalidReview => _pick('One or more details are invalid. Review all steps.', 'एक या ज़्यादा जानकारी गलत है। सारे कदम जांचें।', 'Ek ya zyada jaankari galat hai. Saare kadam check karein.');
  String get onlySplyzoCanConfirmNextShipmentStatus => _pick('Only Splyzo can confirm the next shipment status. ', 'अगली शिपमेंट स्थिति सिर्फ Splyzo पक्का कर सकता है।', 'Agli shipment sthiti sirf Splyzo pakka kar sakta hai.');
  String get onlyCompletePhysicallyReceivedReturnQualifiesAnd => _pick('Only a complete physically received return qualifies, and the issuer must be independent of its goods receiver. Splyzo validates this and calculates all tax. Issuing a credit note is not a refund.', 'सिर्फ पूरी असल मिली वापसी मान्य है, और जारी करने वाला सामान लेने वाले से अलग होना चाहिए। Splyzo यह जांचता है और सारा टैक्स निकालता है। क्रेडिट नोट जारी करना रिफंड नहीं है।', 'Sirf poori asal mili wapsi maanya hai, aur jaari karne wala samaan lene wale se alag hona chahiye. Splyzo ye check karta hai aur saara tax nikalta hai. Credit note jaari karna refund nahi hai.');
  String get openAndroidAppToUseSecureCheckout => _pick('Open the Android app to use secure checkout.', 'सुरक्षित चेकआउट के लिए Android ऐप खोलें।', 'Surakshit checkout ke liye Android app kholein.');
  String get orderNotConfirmedCheckAgain => _pick('Order not confirmed. Check again.', 'ऑर्डर पक्का नहीं हुआ। फिर जांचें।', 'Order pakka nahi hua. Phir check karein.');
  String get orderNotConfirmedCheckYourOrdersBefore => _pick('Order not confirmed. Check your orders before trying again.', 'ऑर्डर पक्का नहीं हुआ। फिर कोशिश से पहले अपने ऑर्डर जांचें।', 'Order pakka nahi hua. Phir try se pehle apne order check karein.');
  String get orderQueueUnavailablePreviousOrderDetailsWere => _pick('Order queue unavailable. Previous order details were cleared.', 'ऑर्डर सूची उपलब्ध नहीं है। पिछली ऑर्डर जानकारी साफ कर दी गई।', 'Order list uplabdh nahi hai. Pichhli order jaankari saaf kar di gayi.');
  String get orderRecordsCouldNotBeReadTry => _pick('Order records could not be read. Try again.', 'ऑर्डर रिकॉर्ड पढ़े नहीं जा सके। फिर कोशिश करें।', 'Order record padhe nahi ja sake. Phir try karein.');
  String get orderRecoveryDetailsCouldNotBeVerified => _pick('Order recovery details could not be verified. Check the latest price.', 'ऑर्डर रिकवरी जानकारी जांची नहीं जा सकी। ताज़ा कीमत देखें।', 'Order recovery jaankari check nahi ho saki. Taaza keemat dekhein.');
  String get orderReference => _pick('Order reference', 'ऑर्डर संदर्भ', 'Order sandarbh');
  String get outcomeUncertainCloseAndRefreshBeforeAny => _pick('Outcome uncertain. Close and refresh before any retry.', 'परिणाम पक्का नहीं है। कोई फिर कोशिश से पहले बंद करके फिर देखें।', 'Parinaam pakka nahi hai. Koi phir try se pehle band karke phir dekhein.');
  String get outcomeUncertainCloseAndRefreshNeverSubmit => _pick('Outcome uncertain. Close and refresh; never submit a new receipt intent.', 'परिणाम पक्का नहीं है। बंद करके फिर देखें; नई रसीद मांग कभी जमा न करें।', 'Parinaam pakka nahi hai. Band karke phir dekhein; nayi raseed maang kabhi jama na karein.');
  String get outcomeUncertainRefreshShipmentsBeforeTryingAgain => _pick('Outcome uncertain. Refresh shipments before trying again.', 'परिणाम पक्का नहीं है। फिर कोशिश से पहले शिपमेंट फिर देखें।', 'Parinaam pakka nahi hai. Phir try se pehle shipment phir dekhein.');
  String get outcomeUncertainRefreshWarehousesBeforeTryingAgain => _pick('Outcome uncertain. Refresh warehouses before trying again.', 'परिणाम पक्का नहीं है। फिर कोशिश से पहले गोदाम फिर देखें।', 'Parinaam pakka nahi hai. Phir try se pehle godam phir dekhein.');
  String get outcomeUnknownRefreshBeforeTryingAgainDo => _pick('Outcome unknown. Refresh before trying again; do not duplicate an invoice or receipt.', 'परिणाम पता नहीं है। फिर कोशिश से पहले पेज फिर देखें; इनवॉइस या रसीद दोबारा न बनाएं।', 'Parinaam pata nahi hai. Phir try se pehle page refresh karein; invoice ya raseed dobara na banayein.');
  String get outcomeUnknownRefreshOrdersBeforeAttemptingAnother => _pick('Outcome unknown. Refresh orders before attempting another action.', 'परिणाम पता नहीं है। दूसरा काम करने से पहले ऑर्डर फिर देखें।', 'Parinaam pata nahi hai. Doosra kaam karne se pehle order phir dekhein.');
  String get paymentIsBeingVerifiedRefreshThisOrder => _pick('Payment is being verified. Refresh this order before starting another payment.', 'पेमेंट जांचा जा रहा है। दूसरा पेमेंट शुरू करने से पहले यह ऑर्डर फिर देखें।', 'Payment check ho raha hai. Doosra payment shuru karne se pehle ye order phir dekhein.');
  String get paymentNotConfirmedYetCheckStatusBefore => _pick('Payment not confirmed yet. Check status before trying again.', 'पेमेंट अभी पक्का नहीं हुआ। फिर कोशिश से पहले स्थिति जांचें।', 'Payment abhi pakka nahi hua. Phir try se pehle sthiti check karein.');
  String get paymentNotConfirmedYetCheckYourOrder => _pick('Payment not confirmed yet. Check your order status before trying again.', 'पेमेंट अभी पक्का नहीं हुआ। फिर कोशिश से पहले ऑर्डर स्थिति जांचें।', 'Payment abhi pakka nahi hua. Phir try se pehle order sthiti check karein.');
  String get paymentStatusIsUnclearContactSupportBefore => _pick('Payment status is unclear. Contact support before paying again.', 'पेमेंट स्थिति साफ नहीं है। फिर पेमेंट से पहले सपोर्ट से बात करें।', 'Payment sthiti saaf nahi hai. Phir payment se pehle support se baat karein.');
  String get physicalReceiptNotConfirmedRefreshBeforeTrying => _pick('Physical receipt not confirmed. Refresh before trying again.', 'असली प्राप्ति पक्का नहीं हुई। फिर कोशिश से पहले पेज फिर देखें।', 'Asli prapti pakka nahi hui. Phir try se pehle page refresh karein.');
  String get pleaseAddSubjectAndMessageOfAt => _pick('Please add a subject and message of at least 8 characters each.', 'विषय और संदेश दोनों कम से कम 8 अक्षरों के लिखें।', 'Vishay aur sandesh dono kam se kam 8 aksharon ke likhein.');
  String get pleaseCheckDetailsAndTryAgain => _pick('Please check the details and try again.', 'जानकारी जांचें और फिर कोशिश करें।', 'Jaankari check karein aur phir try karein.');
  String get pricingOutcomeIsUncertainCloseAndRefresh => _pick('Pricing outcome is uncertain. Close and refresh before another change.', 'कीमत परिणाम पक्का नहीं है। दूसरा बदलाव करने से पहले बंद करके फिर देखें।', 'Keemat parinaam pakka nahi hai. Doosra badlav karne se pehle band karke phir dekhein.');
  String get pricingWasNotConfirmedReviewTierRules => _pick('Pricing was not confirmed. Review the tier rules.', 'कीमत पक्का नहीं हुई। स्तर नियम जांचें।', 'Keemat pakka nahi hui. Star niyam check karein.');
  String get privatePreviewUnavailable => _pick('Private preview unavailable.', 'प्राइवेट झलक उपलब्ध नहीं है।', 'Private jhalak uplabdh nahi hai.');
  String get productSuggestionsAreNotAvailableOnThis => _pick('Product suggestions are not available on this server yet.', 'प्रोडक्ट सुझाव इस सर्वर पर अभी उपलब्ध नहीं हैं।', 'Product sujhav is server par abhi uplabdh nahi hain.');
  String get quantityMustBePositive => _pick('Quantity must be positive.', 'मात्रा शून्य से बड़ी होनी चाहिए।', 'Matra shunya se badi honi chahiye.');
  String get quoteWasNotConfirmedCheckValuesOr => _pick('Quote was not confirmed. Check values or contact support.', 'रेट पक्का नहीं हुआ। कीमत जांचें या सपोर्ट से बात करें।', 'Rate pakka nahi hua. Keemat check karein ya support se baat karein.');
  String get receiptOutcomeIsUncertainRefreshBeforeAttempting => _pick('Receipt outcome is uncertain. Refresh before attempting again.', 'रसीद परिणाम पक्का नहीं है। फिर कोशिश से पहले पेज फिर देखें।', 'Raseed parinaam pakka nahi hai. Phir try se pehle page refresh karein.');
  String get recordCashFromDelivery => _pick('Record cash from delivery', 'डिलीवरी से कैश दर्ज करें', 'Delivery se cash darj karein');
  String get reopenThisQuotation => _pick('Reopen this quotation?', 'यह रेट फिर खोलें?', 'Ye rate phir kholein?');
  String get requestStockedRevision => _pick('Request a stocked revision?', 'स्टॉक वाला बदलाव मांगें?', 'Stock wala badlav maangein?');
  String get returnQuantityMustBePositive => _pick('Return quantity must be positive.', 'वापसी मात्रा शून्य से बड़ी होनी चाहिए।', 'Wapsi matra shunya se badi honi chahiye.');
  String get returnTerms => _pick('Return terms', 'वापसी शर्तें', 'Wapsi shartein');
  String get reviewSubmittedForModeration => _pick('Review submitted for moderation.', 'राय जांच के लिए जमा हो गई।', 'Raay jaanch ke liye jama ho gayi.');
  String get reviewSelectedClosureDates => _pick('Review the selected closure dates.', 'चुनी बंद तारीखें जांचें।', 'Chuni band tareekhein check karein.');
  String get reviewedRejectedQuantitiesRemainUndeliveredContactSupport => _pick('Reviewed: rejected quantities remain undelivered. Contact Support for separate financial review.', 'जांच हो गई: रिजेक्ट मात्रा डिलीवर नहीं हुई। अलग पैसे जांच के लिए सपोर्ट से बात करें।', 'Jaanch ho gayi: reject matra deliver nahi hui. Alag paise jaanch ke liye support se baat karein.');
  String get revisionSubmittedForApproval => _pick('Revision submitted for approval.', 'बदलाव मंज़ूरी के लिए जमा हो गया।', 'Badlav manzoori ke liye jama ho gaya.');
  String get saveMinimum => _pick('Save minimum', 'न्यूनतम सेव करें', 'Nayuntam save karein');
  String get saveStockEntry => _pick('Save stock entry', 'स्टॉक एंट्री सेव करें', 'Stock entry save karein');
  String get savedCheckoutCouldNotBeVerifiedAnd => _pick('Saved checkout could not be verified and was cleared. No order was placed with incomplete details. Review a new price.', 'सेव चेकआउट जांचा नहीं जा सका और साफ कर दिया गया। अधूरी जानकारी से कोई ऑर्डर नहीं दिया गया। नई कीमत जांचें।', 'Save checkout check nahi ho saka aur saaf kar diya gaya. Adhoori jaankari se koi order nahi diya gaya. Nayi keemat check karein.');
  String get savedShoppingSelectionsCouldNotBeStored => _pick('Saved shopping selections could not be stored. Review discounts before paying.', 'सेव खरीद चुनाव रखे नहीं जा सके। पेमेंट से पहले छूट जांचें।', 'Save khareed chunav rakhe nahi ja sake. Payment se pehle chhoot check karein.');
  String get savedToYourWishlist => _pick('Saved to your wishlist', 'आपकी पसंद सूची में सेव हो गया', 'Aapki pasand list mein save ho gaya');
  String get secureAccountRequired => _pick('Secure account required', 'सुरक्षित अकाउंट चाहिए', 'Surakshit account chahiye');
  String get secureAccountVerificationIsUnavailablePleaseRetry => _pick('Secure account verification is unavailable. Please retry.', 'सुरक्षित अकाउंट जांच उपलब्ध नहीं है। फिर कोशिश करें।', 'Surakshit account jaanch uplabdh nahi hai. Phir try karein.');
  String get secureSignInIsNotConfiguredFor => _pick('Secure sign-in is not configured for this build.', 'इस बिल्ड के लिए सुरक्षित लॉगिन सेट नहीं है।', 'Is build ke liye surakshit login set nahi hai.');
  String get shipmentActionNotConfirmedRefreshBeforeTrying => _pick('Shipment action not confirmed. Refresh before trying again.', 'शिपमेंट काम पक्का नहीं हुआ। फिर कोशिश से पहले पेज फिर देखें।', 'Shipment kaam pakka nahi hua. Phir try se pehle page refresh karein.');
  String get shipmentStateOrStockAllocationChangedRefresh => _pick('Shipment state or stock allocation changed. Refresh before a new action.', 'शिपमेंट स्थिति या रखा स्टॉक बदल गया। नए काम से पहले पेज फिर देखें।', 'Shipment sthiti ya rakha stock badal gaya. Naye kaam se pehle page refresh karein.');
  String get signInToContinue => _pick('Sign in to continue.', 'आगे बढ़ने के लिए लॉगिन करें।', 'Aage badhne ke liye login karein.');
  String get signInToSaveYourDeliveryAddress => _pick('Sign in to save your delivery address.', 'डिलीवरी पता सेव करने के लिए लॉगिन करें।', 'Delivery pata save karne ke liye login karein.');
  String get signOut70d4 => _pick('Sign out?', 'लॉग आउट करें?', 'Log out karein?');
  String get signInCouldNotConnectPleaseRetry => _pick('Sign-in could not connect. Please retry.', 'लॉगिन जुड़ नहीं सका। फिर कोशिश करें।', 'Login jud nahi saka. Phir try karein.');
  String get signInCouldNotConnectYouCan => _pick('Sign-in could not connect. You can still browse materials.', 'लॉगिन जुड़ नहीं सका। आप फिर भी मैटेरियल देख सकते हैं।', 'Login jud nahi saka. Aap phir bhi material dekh sakte hain.');
  String get signInWasCancelled => _pick('Sign-in was cancelled.', 'लॉगिन रद्द हो गया।', 'Login cancel ho gaya.');
  String get signOutCouldNotCompletePleaseRetry => _pick('Sign-out could not complete. Please retry.', 'लॉग आउट पूरा नहीं हुआ। फिर कोशिश करें।', 'Log out poora nahi hua. Phir try karein.');
  String get signedOutLocallyRemoteRevocationWasNot => _pick('Signed out locally; remote revocation was not confirmed.', 'इस डिवाइस से लॉग आउट हो गया; दूर से रद्द होने की पुष्टि नहीं हुई।', 'Is device se log out ho gaya; door se cancel hone ki pushti nahi hui.');
  String get signedOutOnThisDeviceButRemote => _pick('Signed out on this device, but remote revocation could not complete. Please retry when online.', 'इस डिवाइस से लॉग आउट हो गया, लेकिन दूर से रद्द करना पूरा नहीं हुआ। ऑनलाइन होने पर फिर कोशिश करें।', 'Is device se log out ho gaya, lekin door se cancel karna poora nahi hua. Online hone par phir try karein.');
  String get splyzoCreatesInvoiceNumberGstTaxableAmounts => _pick('Splyzo creates the invoice number, GST, taxable amounts and snapshots from the authoritative order. You cannot supply prices or tax. This is a statutory record.', 'Splyzo असली ऑर्डर से इनवॉइस नंबर, GST, टैक्स वाली रकम और स्नैपशॉट बनाता है। आप कीमत या टैक्स नहीं दे सकते। यह कानूनी रिकॉर्ड है।', 'Splyzo asli order se invoice number, GST, tax wali rakam aur snapshot banata hai. Aap keemat ya tax nahi de sakte. Ye kanooni record hai.');
  String get splyzoIsNotConfiguredForThisBuild => _pick('Splyzo is not configured for this build.', 'इस बिल्ड के लिए Splyzo सेट नहीं है।', 'Is build ke liye Splyzo set nahi hai.');
  String get splyzoWillCheckPaymentOrCashOn => _pick('Splyzo will check payment or cash-on-delivery eligibility and reserved stock before confirming this order.', 'Splyzo इस ऑर्डर को पक्का करने से पहले पेमेंट या कैश-ऑन-डिलीवरी योग्यता और रखा स्टॉक जांचेगा।', 'Splyzo is order ko pakka karne se pehle payment ya cash-on-delivery yogyata aur rakha stock check karega.');
  String get stay => _pick('Stay', 'रुकें', 'Rukein');
  String get stayHere => _pick('Stay here', 'यहीं रुकें', 'Yahin rukein');
  String get staySignedIn => _pick('Stay signed in', 'लॉगिन रहें', 'Login rahein');
  String get stockEntrySaved => _pick('Stock entry saved.', 'स्टॉक एंट्री सेव हो गई।', 'Stock entry save ho gayi.');
  String get stockRemainsManagedInInventoryOpeningHours => _pick('Stock remains managed in Inventory. Opening hours and delivery estimates require admin approval. All dates and times are IST.', 'स्टॉक इन्वेंटरी में ही संभलता है। खुलने का समय और डिलीवरी अंदाज़ के लिए एडमिन मंज़ूरी चाहिए। सारी तारीख और समय IST हैं।', 'Stock inventory mein hi sambhalta hai. Khulne ka samay aur delivery andaz ke liye admin manzoori chahiye. Saari tareekh aur samay IST hain.');
  String get submissionMayHaveCommittedCloseAndRefresh => _pick('Submission may have committed. Close and refresh quote history before trying again.', 'जमा शायद हो गया है। फिर कोशिश से पहले बंद करके रेट इतिहास फिर देखें।', 'Jama shayad ho gaya hai. Phir try se pehle band karke rate itihaas phir dekhein.');
  String get submissionOutcomeIsUncertainCloseAndRefresh => _pick('Submission outcome is uncertain. Close and refresh to check status.', 'जमा परिणाम पक्का नहीं है। स्थिति जांचने के लिए बंद करके फिर देखें।', 'Jama parinaam pakka nahi hai. Sthiti check karne ke liye band karke phir dekhein.');
  String get submit => _pick('Submit', 'जमा करें', 'Jama karein');
  String get submitForApproval => _pick('Submit for approval', 'मंज़ूरी के लिए जमा करें', 'Manzoori ke liye jama karein');
  String get submitRevisionForReview => _pick('Submit revision for review?', 'बदलाव जांच के लिए जमा करें?', 'Badlav jaanch ke liye jama karein?');
  String get submitThisListingForReview => _pick('Submit this listing for review?', 'यह लिस्टिंग जांच के लिए जमा करें?', 'Ye listing jaanch ke liye jama karein?');
  String get supplierRfqAccessWasChangedOrRevoked => _pick('Supplier RFQ access was changed or revoked.', 'सप्लायर RFQ एक्सेस बदल गया या वापस ले लिया गया।', 'Supplier RFQ access badal gaya ya wapas le liya gaya.');
  String get supplierAccessChangedRecheckCurrentPermissions => _pick('Supplier access changed. Recheck current permissions.', 'सप्लायर एक्सेस बदल गया। मौजूदा अनुमति फिर जांचें।', 'Supplier access badal gaya. Maujuda anumati phir check karein.');
  String get supplierAccessIsNotVerifiedDoNot => _pick('Supplier access is not verified. Do not submit again.', 'सप्लायर एक्सेस जांचा नहीं गया है। फिर जमा न करें।', 'Supplier access check nahi hua hai. Phir jama na karein.');
  String get supplierAccessWasRevokedOrThisOrder => _pick('Supplier access was revoked or this order is unavailable.', 'सप्लायर एक्सेस वापस ले लिया गया या यह ऑर्डर उपलब्ध नहीं है।', 'Supplier access wapas le liya gaya ya ye order uplabdh nahi hai.');
  String get supplierFinancePermissionOrBusinessAccessChanged => _pick('Supplier finance permission or business access changed.', 'सप्लायर फाइनेंस अनुमति या बिज़नेस एक्सेस बदल गया।', 'Supplier finance anumati ya business access badal gaya.');
  String get supplierMembershipOrThisOrderIsNo => _pick('Supplier membership or this order is no longer authorized.', 'सप्लायर सदस्यता या यह ऑर्डर अब अधिकृत नहीं है।', 'Supplier sadasyata ya ye order ab adhikrit nahi hai.');
  String get supplierPermissionChangedRecheckAccessBeforeActing => _pick('Supplier permission changed. Recheck access before acting.', 'सप्लायर अनुमति बदल गई। काम से पहले एक्सेस फिर जांचें।', 'Supplier anumati badal gayi. Kaam se pehle access phir check karein.');
  String get supplierPermissionChangedRecheckAccessBeforeContinuing => _pick('Supplier permission changed. Recheck access before continuing.', 'सप्लायर अनुमति बदल गई। आगे बढ़ने से पहले एक्सेस फिर जांचें।', 'Supplier anumati badal gayi. Aage badhne se pehle access phir check karein.');
  String get supplierPermissionChangedRecheckYourActiveMembership => _pick('Supplier permission changed. Recheck your active membership.', 'सप्लायर अनुमति बदल गई। चालू सदस्यता फिर जांचें।', 'Supplier anumati badal gayi. Chalu sadasyata phir check karein.');
  String get supplierPermissionChangedRecheckYourRole => _pick('Supplier permission changed. Recheck your role.', 'सप्लायर अनुमति बदल गई। अपनी भूमिका फिर जांचें।', 'Supplier anumati badal gayi. Apni bhoomika phir check karein.');
  String get supplierPermissionWasChangedRecheckAccess => _pick('Supplier permission was changed. Recheck access.', 'सप्लायर अनुमति बदल गई। एक्सेस फिर जांचें।', 'Supplier anumati badal gayi. Access phir check karein.');
  String get supplierPermissionsChangedCloseAndRecheckAccess => _pick('Supplier permissions changed. Close and recheck access.', 'सप्लायर अनुमति बदल गई। बंद करके एक्सेस फिर जांचें।', 'Supplier anumati badal gayi. Band karke access phir check karein.');
  String get supplierPermissionsChangedRecheckYourMembership => _pick('Supplier permissions changed. Recheck your membership.', 'सप्लायर अनुमति बदल गई। अपनी सदस्यता फिर जांचें।', 'Supplier anumati badal gayi. Apni sadasyata phir check karein.');
  String get supplierPermissionsChangedRefreshYourAccount => _pick('Supplier permissions changed. Refresh your account.', 'सप्लायर अनुमति बदल गई। अकाउंट फिर देखें।', 'Supplier anumati badal gayi. Account phir dekhein.');
  String get splyzoDashboardServiceIsTemporarilyUnavailable => _pick('The Splyzo dashboard service is temporarily unavailable.', 'Splyzo डैशबोर्ड सेवा कुछ समय के लिए बंद है।', 'Splyzo dashboard seva kuch samay ke liye band hai.');
  String get applicationResponseCouldNotBeVerifiedNo => _pick('The application response could not be verified. No approval or access is assumed.', 'अर्ज़ी जवाब जांचा नहीं जा सका। कोई मंज़ूरी या एक्सेस माना नहीं गया है।', 'Arzi jawab check nahi ho saka. Koi manzoori ya access mana nahi gaya hai.');
  String get backendRejectedThisHandoverOrQuantityCheck => _pick('The backend rejected this handover or quantity. Check the details.', 'सर्वर ने यह हैंडओवर या मात्रा नहीं मानी। जानकारी जांचें।', 'Server ne ye handover ya matra nahi mani. Jaankari check karein.');
  String get backendReturnedInvalidSupplierAccessRecord => _pick('The backend returned an invalid supplier access record.', 'सर्वर ने गलत सप्लायर एक्सेस रिकॉर्ड दिया।', 'Server ne galat supplier access record diya.');
  String get catalogAdministratorMustApproveThisListingBefore => _pick('The catalog administrator must approve this listing before it becomes public.', 'यह लिस्टिंग सबको दिखने से पहले कैटलॉग एडमिन को मंज़ूर करनी होगी।', 'Ye listing sabko dikhne se pehle catalog admin ko manzoor karni hogi.');
  String get connectionIsTakingTooLongPleaseRetry => _pick('The connection is taking too long. Please retry.', 'कनेक्शन में बहुत समय लग रहा है। फिर कोशिश करें।', 'Connection mein bahut samay lag raha hai. Phir try karein.');
  String get customerMustRequestNewPriceQuoteAnd => _pick('The customer must request a new price quote and confirm delivery again.', 'ग्राहक को नया रेट मांगना होगा और डिलीवरी फिर पक्का करनी होगी।', 'Customer ko naya rate maangna hoga aur delivery phir pakka karni hogi.');
  String get galleryIsFullRemoveSelectedPhotoOr => _pick('The gallery is full. Remove the selected photo or refresh the gallery capacity.', 'गैलरी भर गई है। चुनी फोटो हटाएं या गैलरी क्षमता फिर देखें।', 'Gallery bhar gayi hai. Chuni photo hatayein ya gallery kshamata phir dekhein.');
  String get listingChangedCloseAndRefreshBeforeEditing => _pick('The listing changed. Close and refresh before editing again.', 'लिस्टिंग बदल गई। फिर बदलने से पहले बंद करके फिर देखें।', 'Listing badal gayi. Phir badalne se pehle band karke phir dekhein.');
  String get publishedPolicyCouldNotBeReadPlease => _pick('The published policy could not be read. Please try again.', 'छपी नीति पढ़ी नहीं जा सकी। फिर कोशिश करें।', 'Chhapi neeti padhi nahi ja saki. Phir try karein.');
  String get requestMayHaveReachedServerRefreshTo => _pick('The request may have reached the server. Refresh to check the result before retrying.', 'मांग सर्वर तक पहुंच गई होगी। फिर कोशिश से पहले परिणाम जांचने के लिए पेज फिर देखें।', 'Maang server tak pahunch gayi hogi. Phir try se pehle parinaam check karne ke liye page refresh karein.');
  String get revisionMayAlreadyExistYourSavedRequest => _pick('The revision may already exist. Your saved request can be reopened and retried safely on this device.', 'बदलाव पहले से मौजूद होगा। आपकी सेव मांग इस डिवाइस पर सुरक्षित फिर खोली और कोशिश की जा सकती है।', 'Badlav pehle se maujood hoga. Aapki save maang is device par surakshit phir kholi aur try ki ja sakti hai.');
  String get serverRejectedDuplicateOrConflictingActionRefresh => _pick('The server rejected a duplicate or conflicting action. Refresh and review before retrying.', 'सर्वर ने दोहरा या टकराता काम नहीं माना। फिर कोशिश से पहले पेज फिर देखें और जांचें।', 'Server ne dohra ya takrata kaam nahi mana. Phir try se pehle page refresh karein aur check karein.');
  String get serviceIsTemporarilyUnavailablePleaseRetry => _pick('The service is temporarily unavailable. Please retry.', 'सेवा कुछ समय के लिए बंद है। फिर कोशिश करें।', 'Seva kuch samay ke liye band hai. Phir try karein.');
  String get serviceReturnedUnreadableResponsePleaseRetry => _pick('The service returned an unreadable response. Please retry.', 'सेवा ने न पढ़ा जाने वाला जवाब दिया। फिर कोशिश करें।', 'Seva ne na padha jane wala jawab diya. Phir try karein.');
  String get supplierMustLinkApprovedStockedOffersThis => _pick('The supplier must link approved stocked offers. This does not accept the quotation or create an order.', 'सप्लायर को मंज़ूर स्टॉक ऑफर जोड़ने होंगे। इससे रेट स्वीकार नहीं होता और ऑर्डर नहीं बनता।', 'Supplier ko manzoor stock offer jodne honge. Isse rate accept nahi hota aur order nahi banta.');
  String get thisRfqOrQuotationWasRevisedRefresh => _pick('This RFQ or quotation was revised. Refresh the invitation.', 'यह RFQ या रेट बदल गया। बुलावा फिर देखें।', 'Ye RFQ ya rate badal gaya. Bulaava phir dekhein.');
  String get thisAccountDoesNotCurrentlyHaveAccess => _pick('This account does not currently have access to that supplier.', 'इस अकाउंट को अभी उस सप्लायर का एक्सेस नहीं है।', 'Is account ko abhi us supplier ka access nahi hai.');
  String get thisAccountIsNotPermittedToAccess => _pick('This account is not permitted to access that application.', 'इस अकाउंट को उस अर्ज़ी का एक्सेस नहीं है।', 'Is account ko us arzi ka access nahi hai.');
  String get thisActionIsNotAvailableForYour => _pick('This action is not available for your account.', 'यह काम आपके अकाउंट के लिए उपलब्ध नहीं है।', 'Ye kaam aapke account ke liye uplabdh nahi hai.');
  String get thisBuildIsNotConfiguredForProduction => _pick('This build is not configured for production.', 'यह बिल्ड प्रोडक्शन के लिए सेट नहीं है।', 'Ye build production ke liye set nahi hai.');
  String get thisDealCouldNotBeVerifiedRefresh => _pick('This deal could not be verified. Refresh deals.', 'यह डील जांची नहीं जा सकी। डील फिर देखें।', 'Ye deal check nahi ho saki. Deal phir dekhein.');
  String get thisDealIsNoLongerAvailableFor => _pick('This deal is no longer available for your address. Refresh deals.', 'यह डील आपके पते के लिए अब उपलब्ध नहीं है। डील फिर देखें।', 'Ye deal aapke pate ke liye ab uplabdh nahi hai. Deal phir dekhein.');
  String get thisItemOrServiceIsUnavailable => _pick('This item or service is unavailable.', 'यह चीज़ या सेवा उपलब्ध नहीं है।', 'Ye cheez ya seva uplabdh nahi hai.');
  String get thisListIsTooLongToLoad => _pick('This list is too long to load completely. Please retry.', 'यह सूची पूरी लोड करने के लिए बहुत लंबी है। फिर कोशिश करें।', 'Ye list poori load karne ke liye bahut lambi hai. Phir try karein.');
  String get thisOrderHasNoItemsToReorder => _pick('This order has no items to reorder.', 'इस ऑर्डर में दोबारा ऑर्डर करने को कोई चीज़ नहीं है।', 'Is order mein dobara order karne ko koi cheez nahi hai.');
  String get thisPriceQuoteCouldNotBeVerified => _pick('This price quote could not be verified. Check a new price.', 'यह रेट जांचा नहीं जा सका। नई कीमत देखें।', 'Ye rate check nahi ho saka. Nayi keemat dekhein.');
  String get thisPriceQuoteExpiredReviewLatestPrices => _pick('This price quote expired. Review the latest prices.', 'यह रेट खत्म हो गया। ताज़ा कीमतें जांचें।', 'Ye rate khatam ho gaya. Taaza keematein check karein.');
  String get thisRecordsCashCollectionClaimNotVerified => _pick('This records a cash-collection claim, NOT verified payment. Independent Splyzo finance review is required.', 'यह कैश वसूली का दावा दर्ज करता है, पक्का पेमेंट नहीं। अलग Splyzo फाइनेंस जांच चाहिए।', 'Ye cash vasooli ka dawa darj karta hai, pakka payment nahi. Alag Splyzo finance jaanch chahiye.');
  String get thisSavedRevisionIsTooOldTo => _pick('This saved revision is too old to retry safely. Contact support to check its review history.', 'यह सेव बदलाव सुरक्षित फिर कोशिश के लिए बहुत पुराना है। इसकी जांच जानकारी के लिए सपोर्ट से बात करें।', 'Ye save badlav surakshit phir try ke liye bahut purana hai. Iski jaanch jaankari ke liye support se baat karein.');
  String get thisSubmissionWillNoLongerBeReviewed => _pick('This submission will no longer be reviewed.', 'यह जमा अब जांचा नहीं जाएगा।', 'Ye jama ab check nahi hoga.');
  String get thisSupplierDoesNotBelongToYour => _pick('This supplier does not belong to your verified account.', 'यह सप्लायर आपके जांचे अकाउंट का नहीं है।', 'Ye supplier aapke check kiye account ka nahi hai.');
  String get tooManyAttemptsCustomerOtpMayBe => _pick('Too many attempts. Customer OTP may be temporarily locked.', 'बहुत ज़्यादा कोशिशें। ग्राहक OTP कुछ समय के लिए बंद हो सकता है।', 'Bahut zyada koshishein. Customer OTP kuch samay ke liye band ho sakta hai.');
  String get tooManyRequestsPleaseWaitAndRetry => _pick('Too many requests. Please wait and retry.', 'बहुत ज़्यादा मांगें। रुककर फिर कोशिश करें।', 'Bahut zyada maangein. Rukkar phir try karein.');
  String get turnOnLocationServicesOrSearchManually => _pick('Turn on location services or search manually.', 'लोकेशन सेवा चालू करें या खुद खोजें।', 'Location seva chalu karein ya khud khojein.');
  String get unableToConnectCheckYourInternetAnd => _pick('Unable to connect. Check your internet and retry.', 'जुड़ नहीं सके। इंटरनेट जांचकर फिर कोशिश करें।', 'Jud nahi sake. Internet check karke phir try karein.');
  String get unableToOpenSecurePaymentRefreshYour => _pick('Unable to open secure payment. Refresh your order before retrying.', 'सुरक्षित पेमेंट खुल नहीं सका। फिर कोशिश से पहले ऑर्डर फिर देखें।', 'Surakshit payment khul nahi saka. Phir try se pehle order phir dekhein.');
  String get unableToOpenThisPhotoTryAgain => _pick('Unable to open this photo. Try again.', 'यह फोटो खुल नहीं सकी। फिर कोशिश करें।', 'Ye photo khul nahi saki. Phir try karein.');
  String get unableToRemoveSavedOffer => _pick('Unable to remove saved offer.', 'सेव ऑफर हटाया नहीं जा सका।', 'Save offer hataya nahi ja saka.');
  String get unableToSavePriceTiers => _pick('Unable to save price tiers.', 'कीमत स्तर सेव नहीं हुए।', 'Keemat star save nahi hue.');
  String get unableToVerifyCurrentCatalogNoStale => _pick('Unable to verify the current catalog. No stale data is displayed.', 'मौजूदा कैटलॉग जांचा नहीं जा सका। कोई पुरानी जानकारी नहीं दिख रही।', 'Maujuda catalog check nahi ho saka. Koi puraani jaankari nahi dikh rahi.');
  String get unableToVerifySupplierDashboardResponse => _pick('Unable to verify the supplier dashboard response.', 'सप्लायर डैशबोर्ड जवाब जांचा नहीं जा सका।', 'Supplier dashboard jawab check nahi ho saka.');
  String get unableToVerifyYourPhotoSubmissions => _pick('Unable to verify your photo submissions.', 'आपकी फोटो जमा जांची नहीं जा सकीं।', 'Aapki photo jama check nahi ho sakin.');
  String get unexpectedApplicationResponseRefreshYourApplicationsBefore => _pick('Unexpected application response. Refresh your applications before trying again.', 'अर्ज़ी का अनचाहा जवाब। फिर कोशिश से पहले अर्ज़ियां फिर देखें।', 'Arzi ka anchaha jawab. Phir try se pehle arziyaan phir dekhein.');
  String get unexpectedServiceResponsePleaseRetry => _pick('Unexpected service response. Please retry.', 'सेवा का अनचाहा जवाब। फिर कोशिश करें।', 'Seva ka anchaha jawab. Phir try karein.');
  String get unsavedFormsWillBeClosed => _pick('Unsaved forms will be closed.', 'बिना सेव फॉर्म बंद हो जाएंगे।', 'Bina save form band ho jayenge.');
  String get updateCartQuantity => _pick('Update cart quantity?', 'कार्ट मात्रा बदलें?', 'Cart matra badlein?');
  String get uploadLimitReachedPleaseTryLater => _pick('Upload limit reached. Please try later.', 'अपलोड सीमा पूरी हो गई। बाद में कोशिश करें।', 'Upload seema poori ho gayi. Baad mein try karein.');
  String get uploadWasInterruptedCheckYourConnectionAnd => _pick('Upload was interrupted. Check your connection and retry.', 'अपलोड रुक गया। कनेक्शन जांचकर फिर कोशिश करें।', 'Upload ruk gaya. Connection check karke phir try karein.');
  String get use80CharactersOrFewerToSearch => _pick('Use 80 characters or fewer to search materials.', 'मैटेरियल खोजने के लिए 80 या कम अक्षर लिखें।', 'Material khojne ke liye 80 ya kam akshar likhein.');
  String get useBusinessNameWithLettersOrNumbers => _pick('Use a business name with letters or numbers.', 'अक्षर या नंबर वाला बिज़नेस नाम लिखें।', 'Akshar ya number wala business naam likhein.');
  String get useAtLeast8CharactersForYour => _pick('Use at least 8 characters for your review.', 'अपनी राय के लिए कम से कम 8 अक्षर लिखें।', 'Apni raay ke liye kam se kam 8 akshar likhein.');
  String get useLettersNumbersSpacesOrHyphenTo => _pick('Use letters, numbers, spaces or a hyphen to search.', 'खोजने के लिए अक्षर, नंबर, जगह या हाइफन लिखें।', 'Khojne ke liye akshar, number, jagah ya hyphen likhein.');
  String get verifyActualHandover => _pick('Verify actual handover', 'असली हैंडओवर जांचें', 'Asli handover check karein');
  String get weCouldNotConfirmSaveCheckYour => _pick('We could not confirm the save. Check your products before making another change.', 'सेव की पुष्टि नहीं हुई। दूसरा बदलाव करने से पहले प्रोडक्ट जांचें।', 'Save ki pushti nahi hui. Doosra badlav karne se pehle product check karein.');
  String get withdraw => _pick('Withdraw', 'वापस लें', 'Wapas lein');
  String get withdrawDeliveryConfirmation => _pick('Withdraw delivery confirmation?', 'डिलीवरी पुष्टि वापस लें?', 'Delivery pushti wapas lein?');
  String get withdrawPhoto => _pick('Withdraw photo?', 'फोटो वापस लें?', 'Photo wapas lein?');
  String get yourClerkSessionExpiredPleaseSignIn => _pick('Your Clerk session expired. Please sign in again.', 'आपका Clerk सेशन खत्म हो गया। फिर लॉगिन करें।', 'Aapka Clerk session khatam ho gaya. Phir login karein.');
  String get yourClerkSessionExpiredVerifyYourAccount => _pick('Your Clerk session expired. Verify your account again.', 'आपका Clerk सेशन खत्म हो गया। अकाउंट फिर जांचें।', 'Aapka Clerk session khatam ho gaya. Account phir check karein.');
  String get yourClerkSessionHasExpired => _pick('Your Clerk session has expired.', 'आपका Clerk सेशन खत्म हो गया है।', 'Aapka Clerk session khatam ho gaya hai.');
  String get yourClerkSessionNeedsVerificationBeforeLoading => _pick('Your Clerk session needs verification before loading business data.', 'बिज़नेस जानकारी लोड करने से पहले Clerk सेशन जांच चाहिए।', 'Business jaankari load karne se pehle Clerk session jaanch chahiye.');
  String get yourAccountAccessHasChangedCheckAccess => _pick('Your account access has changed. Check access again.', 'आपका अकाउंट एक्सेस बदल गया। एक्सेस फिर जांचें।', 'Aapka account access badal gaya. Access phir check karein.');
  String get yourAccountChangedOpenNewSuggestion => _pick('Your account changed. Open a new suggestion.', 'आपका अकाउंट बदल गया। नया सुझाव खोलें।', 'Aapka account badal gaya. Naya sujhav kholein.');
  String get yourAccountChangedPleaseTryAgain => _pick('Your account changed. Please try again.', 'आपका अकाउंट बदल गया। फिर कोशिश करें।', 'Aapka account badal gaya. Phir try karein.');
  String get yourAccountCouldNotBeVerifiedPlease => _pick('Your account could not be verified. Please sign in again.', 'आपका अकाउंट जांचा नहीं जा सका। फिर लॉगिन करें।', 'Aapka account check nahi ho saka. Phir login karein.');
  String get yourAccountIsBeingPreparedPleaseRetry => _pick('Your account is being prepared. Please retry in a moment.', 'आपका अकाउंट तैयार हो रहा है। थोड़ी देर में फिर कोशिश करें।', 'Aapka account taiyaar ho raha hai. Thodi der mein phir try karein.');
  String get yourAccountIsNotReadyPleaseRetry => _pick('Your account is not ready. Please retry.', 'आपका अकाउंट तैयार नहीं है। फिर कोशिश करें।', 'Aapka account taiyaar nahi hai. Phir try karein.');
  String get yourApprovedSupplierMembershipCouldNotBe => _pick('Your approved supplier membership could not be verified.', 'आपकी मंज़ूर सप्लायर सदस्यता जांची नहीं जा सकी।', 'Aapki manzoor supplier sadasyata check nahi ho saki.');
  String get yourCartChangedOnAnotherDeviceRefresh => _pick('Your cart changed on another device. Refresh and review it.', 'आपका कार्ट दूसरे डिवाइस पर बदल गया। फिर देखकर जांचें।', 'Aapka cart doosre device par badal gaya. Phir dekhkar check karein.');
  String get yourPriceQuoteExpiredCheckLatestPrice => _pick('Your price quote expired. Check the latest price.', 'आपका रेट खत्म हो गया। ताज़ा कीमत देखें।', 'Aapka rate khatam ho gaya. Taaza keemat dekhein.');
  String get yourSavedDeliveryAddressIsUnavailableChoose => _pick('Your saved delivery address is unavailable. Choose another address and check any deals again.', 'आपका सेव डिलीवरी पता उपलब्ध नहीं है। दूसरा पता चुनें और डील फिर जांचें।', 'Aapka save delivery pata uplabdh nahi hai. Doosra pata chunein aur deal phir check karein.');
  String get yourSessionChangedRefreshToContinue => _pick('Your session changed. Refresh to continue.', 'आपका सेशन बदल गया। आगे बढ़ने के लिए पेज फिर देखें।', 'Aapka session badal gaya. Aage badhne ke liye page refresh karein.');
  String get yourSessionExpiredSignInAgain => _pick('Your session expired. Sign in again.', 'आपका सेशन खत्म हो गया। फिर लॉगिन करें।', 'Aapka session khatam ho gaya. Phir login karein.');
  String get yourSupplierAccessChangedRecheckPermissionBefore => _pick('Your supplier access changed. Recheck permission before editing.', 'आपका सप्लायर एक्सेस बदल गया। बदलने से पहले अनुमति फिर जांचें।', 'Aapka supplier access badal gaya. Badalne se pehle anumati phir check karein.');
  String get yourSupplierAccessHasChangedRecheckYour => _pick('Your supplier access has changed. Recheck your active membership.', 'आपका सप्लायर एक्सेस बदल गया। चालू सदस्यता फिर जांचें।', 'Aapka supplier access badal gaya. Chalu sadasyata phir check karein.');
  String get yourSupplierPermissionChangedRecheckAccess => _pick('Your supplier permission changed. Recheck access.', 'आपकी सप्लायर अनुमति बदल गई। एक्सेस फिर जांचें।', 'Aapki supplier anumati badal gayi. Access phir check karein.');
  String get yourUnsavedBusinessDetailsWillBeLost => _pick('Your unsaved business details will be lost.', 'आपकी बिना सेव बिज़नेस जानकारी खो जाएगी।', 'Aapki bina save business jaankari kho jayegi.');

  String get unableToVerifyDashboardNoPreviousFigures => _pick(
        'Unable to verify the supplier dashboard response. No previous figures are displayed.',
        'सप्लायर डैशबोर्ड जवाब जांचा नहीं जा सका। कोई पुराने आंकड़े नहीं दिख रहे।',
        'Supplier dashboard jawab check nahi ho saka. Koi puraane aankde nahi dikh rahe.',
      );

  String get unableToDeleteAddress => _pick('Unable to delete address.', 'पता हटाया नहीं जा सका।', 'Pata hataya nahi ja saka.');
  String get couldNotFindYourLocation => _pick('Could not find your location.', 'आपकी लोकेशन नहीं मिली।', 'Aapki location nahi mili.');
  String get secureSignInCouldNotOpenPlease => _pick('Secure sign-in could not open. Please try again.', 'सुरक्षित लॉगिन खुल नहीं सका। फिर कोशिश करें।', 'Surakshit login khul nahi saka. Phir try karein.');
  String get couldNotFindYourLocationSearchBy => _pick('Could not find your location. Search by area or PIN code.', 'आपकी लोकेशन नहीं मिली। इलाका या PIN कोड से खोजें।', 'Aapki location nahi mili. Ilaaka ya PIN code se khojein.');
  String get unableToCompleteThisActionPleaseRetry => _pick('Unable to complete this action. Please retry.', 'यह काम पूरा नहीं हुआ। फिर कोशिश करें।', 'Ye kaam poora nahi hua. Phir try karein.');
  String get requestedInformationIsUnavailableRefreshToCheck => _pick('The requested information is unavailable. Refresh to check again. If it still cannot be loaded, contact support.', 'मांगी जानकारी उपलब्ध नहीं है। फिर जांचने के लिए पेज फिर देखें। अगर फिर भी लोड न हो, सपोर्ट से बात करें।', 'Maangi jaankari uplabdh nahi hai. Phir check karne ke liye page refresh karein. Agar phir bhi load na ho, support se baat karein.');
  String get pleaseTryAgain => _pick('Please try again.', 'फिर कोशिश करें।', 'Phir try karein.');
  String get couldNotLoadPleaseTryAgain => _pick('Could not load. Please try again.', 'लोड नहीं हुआ। फिर कोशिश करें।', 'Load nahi hua. Phir try karein.');
  String get cartCouldNotBeRead => _pick('Cart could not be read', 'कार्ट पढ़ा नहीं जा सका', 'Cart padha nahi ja saka');
  String get couldNotLoadMaterialsTryAgain => _pick('Could not load materials. Try again.', 'मैटेरियल लोड नहीं हुआ। फिर कोशिश करें।', 'Material load nahi hua. Phir try karein.');
  String get couldNotAddThisMaterialPleaseTry => _pick('Could not add this material. Please try again.', 'यह मैटेरियल जोड़ा नहीं जा सका। फिर कोशिश करें।', 'Ye material joda nahi ja saka. Phir try karein.');
  String get unableToSaveThisOffer => _pick('Unable to save this offer.', 'यह ऑफर सेव नहीं हुआ।', 'Ye offer save nahi hua.');
  String get signInAgain => _pick('Sign in again', 'फिर लॉगिन करें', 'Phir login karein');
  String get accessUnavailable => _pick('Access unavailable', 'एक्सेस उपलब्ध नहीं है', 'Access uplabdh nahi hai');
  String get thisItemIsUnavailable => _pick('This item is unavailable', 'यह चीज़ उपलब्ध नहीं है', 'Ye cheez uplabdh nahi hai');
  String get tooManyRequests => _pick('Too many requests', 'बहुत ज़्यादा मांगें', 'Bahut zyada maangein');
  String get serviceTemporarilyUnavailable => _pick('Service temporarily unavailable', 'सेवा कुछ समय के लिए बंद है', 'Seva kuch samay ke liye band hai');

  String get recoverPreviousCheckout => _pick('Recover previous checkout?', 'पिछला चेकआउट वापस लाएं?', 'Pichhla checkout wapas layein?');
  String get shipment => _pick('Shipment', 'शिपमेंट', 'Bheja gaya samaan');


  String replaceQuantityDeal(String quantity) => _pick(
        'Replace the existing quantity with $quantity to request this deal?',
        'इस डील के लिए मौजूदा मात्रा $quantity से बदलें?',
        'Is deal ke liye maujuda matra $quantity se badlein?',
      );
  String recoverCheckoutBody(String amount) => _pick(
        'Check the same order request for $amount. No new order request will be created.',
        '$amount के लिए वही ऑर्डर मांग जांचें। कोई नई ऑर्डर मांग नहीं बनेगी।',
        '$amount ke liye wahi order maang check karein. Koi nayi order maang nahi banegi.',
      );
  String enterAtLeastChars(int min) => _pick(
        'Enter at least $min characters.',
        'कम से कम $min अक्षर लिखें।',
        'Kam se kam $min akshar likhein.',
      );
  String expiresLine(String when) => _pick(
        'Expires: $when',
        'खत्म होगा: $when',
        'Khatam hoga: $when',
      );
  String shipmentConfirmTitle(String expected) => _pick(
        '$expected shipment?',
        '$expected शिपमेंट?',
        '$expected shipment pakka karein?',
      );
  String shipmentNumberLine(String number) => _pick(
        'Shipment: $number',
        'शिपमेंट: $number',
        'Shipment: $number',
      );
  String stockQuantityLine(String quantity, String unit) => _pick(
        'Quantity: $quantity $unit',
        'मात्रा: $quantity $unit',
        'Matra: $quantity $unit',
      );
  String fromLine(String name) => _pick('From: $name', 'से: $name', 'Se: $name');
  String toLine(String name) => _pick('To: $name', 'तक: $name', 'Tak: $name');
  String reasonLine(String reason) =>
      _pick('Reason: $reason', 'कारण: $reason', 'Kaaran: $reason');
  String materialApprovedLine(String id, String quantity) => _pick(
        'Material $id · approved $quantity',
        'मैटेरियल $id · मंज़ूर $quantity',
        'Material $id · manzoor $quantity',
      );
  String deliveryWindowConfirmBody(String from, String until) => _pick(
        '$from to $until. Confirm only if you can deliver the listed quantities.',
        '$from से $until तक। सिर्फ तभी पक्का करें जब आप लिखी मात्रा डिलीवर कर सकें।',
        '$from se $until tak. Sirf tabhi pakka karein jab aap likhi matra deliver kar sakein.',
      );
  String warehouseStateError(bool activate) => _pick(
        activate
            ? 'Unable to activate. Refresh your warehouse list.'
            : 'Unable to deactivate. Refresh your warehouse list.',
        activate
            ? 'चालू नहीं हो सका। गोदाम सूची फिर देखें।'
            : 'बंद नहीं हो सका। गोदाम सूची फिर देखें।',
        activate
            ? 'Chalu nahi ho saka. Godam list phir dekhein.'
            : 'Band nahi ho saka. Godam list phir dekhein.',
      );

  String get checkExactQuantityAndPriceValuesMinimums => _pick('Check exact quantity and price values: minimums must rise and unit prices cannot increase.', 'सही मात्रा और कीमत जांचें: न्यूनतम बढ़ना चाहिए और यूनिट कीमत बढ़ नहीं सकती।', 'Sahi matra aur keemat check karein: nayuntam badhna chahiye aur unit keemat badh nahi sakti.');
  String get cancellingReleasesAllocatedWarehouseStockBackTo1230 => _pick('Cancelling releases the allocated warehouse stock back to inventory. Only shipments before dispatch can be cancelled.', 'रद्द करने से रखा गोदाम स्टॉक वापस इन्वेंटरी में चला जाएगा। सिर्फ डिस्पैच से पहले की शिपमेंट रद्द हो सकती है।', 'Cancel karne se rakha godam stock wapas inventory mein chala jayega. Sirf dispatch se pehle ki shipment cancel ho sakti hai.');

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
              cartPriceCouldNotBeReadRefresh,
        cartQuantityCouldNotBeReadRefresh,
        newerListingVersionExistsCloseAndRefresh,
        newerVersionExistsCloseAndRefreshListing,
        selectedDealCouldNotBeVerifiedOpen,
        acceptSupplierOrder,
        accessIsHiddenHereNativeSignOut,
        actionNotConfirmedRefreshBeforeRetrying,
        actionWasNotConfirmedRefreshServerRecords,
        addMaterialsSelectAddressAndInviteSuppliers,
        afterAddingWarehouseTurnItOnBefore,
        anyUnpaidProvisionalOrderWillBeCancelled,
        areaSettingsChangedRefreshAndTryAgain,
        askBackendToIssue,
        askCustomerToIssueFreshOtpFrom,
        availabilityAndDeliveryPromises,
        backToMore,
        backendRejectedTransitionPaymentCodSelectionCommitted,
        backendStateConflictPaymentTaxRegistrationOr,
        cancelShipment,
        cancellingReleasesAllocatedWarehouseStockBackTo,
        cannotReachSplyzoPreviousListingDataHas,
        cannotSubmitThisListingVerifyProductAnd,
        checkAndAcceptCurrentDeliveryWindows,
        checkExactQuantityAndPriceValues,
        checkExactRupeeAmountsAndSelectedArea,
        checkStockChange,
        checkExactQuantityWarehouseAndFormDetails,
        checkHighlightedFieldsIncludingPrice,
        checkHighlightedFieldsIncludingProductDetailsAnd,
        checkHighlightedFields,
        checkMaterialsAndConfirmActualAcceptedQuantities,
        checkPriceGstAndOrderQuantities,
        checkReceiptReferenceAndEnteredDetails,
        checkRejectionReasonAndTryAgain,
        checkTimeWindowsDatesQuantitiesAndDelivery,
        checkYourPreviousOrderBeforePlacingAnother,
        checkingYourSignInYourUnsavedChanges,
        checkoutCouldNotBeVerifiedCheckLatest,
        checkoutIsTemporarilyUnavailableYourCartIs,
        chooseJpegPngOrPdf,
        chooseCategorySuchAsCementOrSteel,
        chooseFileSmallerThan10Mib,
        chooseFileUpTo10Mb,
        chooseProductAndCorrectWarehouseS,
        chooseValidPdfJpegOrPngUp,
        chooseUnreviewedDeliveredSupplierOrder,
        chooseMaterialsAndExplainIssueInAt,
        chooseNonOverlappingShopHoursWithClosing,
        chooseYourDeliveryAddressFirstThenReorder,
        clerkCouldNotConnectCheckYourInternet,
        clerkReturnedIncompleteAccountSession,
        clerkSessionExpired,
        clerkSessionExpiredSignInToContinue,
        clerkSignInCouldNotOpenCheck,
        configureTrustedHttpsApiOrigin,
        confirm,
        confirmAcceptance,
        confirmCancel,
        confirmDelivery,
        confirmDeliveryWindow,
        confirmReturnedGoods,
        continueLabel,
        couldNotConfirmSubmissionReturnToApplications,
        couldNotConfirmOrderDecisionRefreshQueue,
        couldNotConfirmSavedAddress,
        couldNotFindIndianDeliveryAddressSearch,
        couldNotLoadAllRecordsPleaseRetry,
        couldNotLoadAllSitesTryAgain,
        couldNotLoadApprovedProductsRetry,
        couldNotLoadStockTryAgain,
        couldNotLoadSupplierApplicationsPleaseRetry,
        couldNotLoadYourDeliveryAreasTry,
        couldNotOpenFilePickerTryAgain,
        couldNotRefreshBusinessDataCheckYour,
        couldNotRestoreSavedCheckoutSelectionsReview,
        couldNotSaveOrderRecoveryDetailsCheck,
        couldNotUploadThisDocumentPleaseRetry,
        couldNotVerifyAccessYourUnsavedChanges,
        couldNotVerifyAvailabilityRevisions,
        couldNotVerifyInvitationsPreviouslyLoadedRfqs,
        couldNotVerifyLiveShipmentsStaleData,
        couldNotVerifySubmissionResponse,
        couldNotVerifySuggestionRetrySameRequest,
        couldNotVerifyConversation,
        couldNotVerifyThisCheckoutPleaseCheck,
        couldNotVerifyThisSupplierPleaseRetry,
        couldNotVerifyYourSupplierAccountPlease,
        couldnTUpdateYourCartTryAgain,
        customerDeliveryOtp,
        customerDeliveryRequests,
        deliveryAddressChangedPleaseCheckAgain,
        deliveryAddressOrAccountChangedOpenDeals,
        deliveryConfirmationCouldNotBeVerifiedCheck,
        deliverySiteSelected,
        deliveryUpdateWasNotConfirmedCheckLatest,
        discard,
        discardRegistration,
        documentUploadIsTemporarilyUnavailable,
        done,
        enterMessage,
        enterProjectName,
        enterSiteNameChooseAvailableAddressAnd,
        enterValidQuantityGreaterThanZeroFor,
        enterVehicleClassExactAmountsAndPositive,
        enterCumulativeQuantitiesActuallyReceivedIncludingZero,
        enterProductYouHaveInYourWarehouse,
        enterQuantityActuallyAcceptedForEachMaterial,
        enterValidExactUnitPricesGstPercentages,
        existingApprovedPromisesStayInEffectUntil,
        financeRecordsCouldNotBeVerifiedOld,
        goodsPhysicallyReceived,
        invalidRequest,
        issueGstDocument,
        issueFullReturnGstCreditNote,
        issueServerCalculatedDocument,
        keepEditing,
        keepRejectedGoodsSeparateFromSellableStock,
        leave,
        leaveUnconfirmedSubmission,
        listingSavedCheckItsApprovalStatus,
        locationPermissionIsUnavailableYouCanSearch,
        materialDetailsCouldNotBeVerified,
        minimumOrderAmount,
        networkOutcomeIsUncertainRefreshCoverageBefore,
        newWarehouse,
        noActivePaymentWindowWasFoundRefresh,
        noActiveWarehouseFoundPleaseActivateWarehouse,
        noOrderWasPlacedReviewNewPrice,
        noSupplierOffersAreAvailableToInvite,
        oneOrMoreDetailsAreInvalidReview,
        onlySplyzoCanConfirmNextShipmentStatus,
        onlyCompletePhysicallyReceivedReturnQualifiesAnd,
        openAndroidAppToUseSecureCheckout,
        orderNotConfirmedCheckAgain,
        orderNotConfirmedCheckYourOrdersBefore,
        orderQueueUnavailablePreviousOrderDetailsWere,
        orderRecordsCouldNotBeReadTry,
        orderRecoveryDetailsCouldNotBeVerified,
        orderReference,
        outcomeUncertainCloseAndRefreshBeforeAny,
        outcomeUncertainCloseAndRefreshNeverSubmit,
        outcomeUncertainRefreshShipmentsBeforeTryingAgain,
        outcomeUncertainRefreshWarehousesBeforeTryingAgain,
        outcomeUnknownRefreshBeforeTryingAgainDo,
        outcomeUnknownRefreshOrdersBeforeAttemptingAnother,
        paymentIsBeingVerifiedRefreshThisOrder,
        paymentNotConfirmedYetCheckStatusBefore,
        paymentNotConfirmedYetCheckYourOrder,
        paymentStatusIsUnclearContactSupportBefore,
        physicalReceiptNotConfirmedRefreshBeforeTrying,
        pleaseAddSubjectAndMessageOfAt,
        pleaseCheckDetailsAndTryAgain,
        pricingOutcomeIsUncertainCloseAndRefresh,
        pricingWasNotConfirmedReviewTierRules,
        privatePreviewUnavailable,
        productSuggestionsAreNotAvailableOnThis,
        quantityMustBePositive,
        quoteWasNotConfirmedCheckValuesOr,
        receiptOutcomeIsUncertainRefreshBeforeAttempting,
        recordCashFromDelivery,
        reopenThisQuotation,
        requestStockedRevision,
        returnQuantityMustBePositive,
        returnTerms,
        reviewSubmittedForModeration,
        reviewSelectedClosureDates,
        reviewedRejectedQuantitiesRemainUndeliveredContactSupport,
        revisionSubmittedForApproval,
        saveMinimum,
        saveStockEntry,
        savedCheckoutCouldNotBeVerifiedAnd,
        savedShoppingSelectionsCouldNotBeStored,
        savedToYourWishlist,
        secureAccountRequired,
        secureAccountVerificationIsUnavailablePleaseRetry,
        secureSignInIsNotConfiguredFor,
        shipmentActionNotConfirmedRefreshBeforeTrying,
        shipmentStateOrStockAllocationChangedRefresh,
        signInToContinue,
        signInToSaveYourDeliveryAddress,
        signOut70d4,
        signInCouldNotConnectPleaseRetry,
        signInCouldNotConnectYouCan,
        signInWasCancelled,
        signOutCouldNotCompletePleaseRetry,
        signedOutLocallyRemoteRevocationWasNot,
        signedOutOnThisDeviceButRemote,
        splyzoCreatesInvoiceNumberGstTaxableAmounts,
        splyzoIsNotConfiguredForThisBuild,
        splyzoWillCheckPaymentOrCashOn,
        stay,
        stayHere,
        staySignedIn,
        stockEntrySaved,
        stockRemainsManagedInInventoryOpeningHours,
        submissionMayHaveCommittedCloseAndRefresh,
        submissionOutcomeIsUncertainCloseAndRefresh,
        submit,
        submitForApproval,
        submitRevisionForReview,
        submitThisListingForReview,
        supplierRfqAccessWasChangedOrRevoked,
        supplierAccessChangedRecheckCurrentPermissions,
        supplierAccessIsNotVerifiedDoNot,
        supplierAccessWasRevokedOrThisOrder,
        supplierFinancePermissionOrBusinessAccessChanged,
        supplierMembershipOrThisOrderIsNo,
        supplierPermissionChangedRecheckAccessBeforeActing,
        supplierPermissionChangedRecheckAccessBeforeContinuing,
        supplierPermissionChangedRecheckYourActiveMembership,
        supplierPermissionChangedRecheckYourRole,
        supplierPermissionWasChangedRecheckAccess,
        supplierPermissionsChangedCloseAndRecheckAccess,
        supplierPermissionsChangedRecheckYourMembership,
        supplierPermissionsChangedRefreshYourAccount,
        splyzoDashboardServiceIsTemporarilyUnavailable,
        applicationResponseCouldNotBeVerifiedNo,
        backendRejectedThisHandoverOrQuantityCheck,
        backendReturnedInvalidSupplierAccessRecord,
        catalogAdministratorMustApproveThisListingBefore,
        connectionIsTakingTooLongPleaseRetry,
        customerMustRequestNewPriceQuoteAnd,
        galleryIsFullRemoveSelectedPhotoOr,
        listingChangedCloseAndRefreshBeforeEditing,
        publishedPolicyCouldNotBeReadPlease,
        requestMayHaveReachedServerRefreshTo,
        revisionMayAlreadyExistYourSavedRequest,
        serverRejectedDuplicateOrConflictingActionRefresh,
        serviceIsTemporarilyUnavailablePleaseRetry,
        serviceReturnedUnreadableResponsePleaseRetry,
        supplierMustLinkApprovedStockedOffersThis,
        thisRfqOrQuotationWasRevisedRefresh,
        thisAccountDoesNotCurrentlyHaveAccess,
        thisAccountIsNotPermittedToAccess,
        thisActionIsNotAvailableForYour,
        thisBuildIsNotConfiguredForProduction,
        thisDealCouldNotBeVerifiedRefresh,
        thisDealIsNoLongerAvailableFor,
        thisItemOrServiceIsUnavailable,
        thisListIsTooLongToLoad,
        thisOrderHasNoItemsToReorder,
        thisPriceQuoteCouldNotBeVerified,
        thisPriceQuoteExpiredReviewLatestPrices,
        thisRecordsCashCollectionClaimNotVerified,
        thisSavedRevisionIsTooOldTo,
        thisSubmissionWillNoLongerBeReviewed,
        thisSupplierDoesNotBelongToYour,
        tooManyAttemptsCustomerOtpMayBe,
        tooManyRequestsPleaseWaitAndRetry,
        turnOnLocationServicesOrSearchManually,
        unableToConnectCheckYourInternetAnd,
        unableToOpenSecurePaymentRefreshYour,
        unableToOpenThisPhotoTryAgain,
        unableToRemoveSavedOffer,
        unableToSavePriceTiers,
        unableToVerifyCurrentCatalogNoStale,
        unableToVerifySupplierDashboardResponse,
        unableToVerifyYourPhotoSubmissions,
        unexpectedApplicationResponseRefreshYourApplicationsBefore,
        unexpectedServiceResponsePleaseRetry,
        unsavedFormsWillBeClosed,
        updateCartQuantity,
        uploadLimitReachedPleaseTryLater,
        uploadWasInterruptedCheckYourConnectionAnd,
        use80CharactersOrFewerToSearch,
        useBusinessNameWithLettersOrNumbers,
        useAtLeast8CharactersForYour,
        useLettersNumbersSpacesOrHyphenTo,
        verifyActualHandover,
        weCouldNotConfirmSaveCheckYour,
        withdraw,
        withdrawDeliveryConfirmation,
        withdrawPhoto,
        yourClerkSessionExpiredPleaseSignIn,
        yourClerkSessionExpiredVerifyYourAccount,
        yourClerkSessionHasExpired,
        yourClerkSessionNeedsVerificationBeforeLoading,
        yourAccountAccessHasChangedCheckAccess,
        yourAccountChangedOpenNewSuggestion,
        yourAccountChangedPleaseTryAgain,
        yourAccountCouldNotBeVerifiedPlease,
        yourAccountIsBeingPreparedPleaseRetry,
        yourAccountIsNotReadyPleaseRetry,
        yourApprovedSupplierMembershipCouldNotBe,
        yourCartChangedOnAnotherDeviceRefresh,
        yourPriceQuoteExpiredCheckLatestPrice,
        yourSavedDeliveryAddressIsUnavailableChoose,
        yourSessionChangedRefreshToContinue,
        yourSessionExpiredSignInAgain,
        yourSupplierAccessChangedRecheckPermissionBefore,
        yourSupplierAccessHasChangedRecheckYour,
        yourSupplierPermissionChangedRecheckAccess,
        yourUnsavedBusinessDetailsWillBeLost,
        unableToVerifyDashboardNoPreviousFigures,
        unableToDeleteAddress,
        couldNotFindYourLocation,
        secureSignInCouldNotOpenPlease,
        couldNotFindYourLocationSearchBy,
        unableToCompleteThisActionPleaseRetry,
        requestedInformationIsUnavailableRefreshToCheck,
        pleaseTryAgain,
        couldNotLoadPleaseTryAgain,
        cartCouldNotBeRead,
        couldNotLoadMaterialsTryAgain,
        couldNotAddThisMaterialPleaseTry,
        unableToSaveThisOffer,
        signInAgain,
        accessUnavailable,
        thisItemIsUnavailable,
        tooManyRequests,
        serviceTemporarilyUnavailable,
        recoverPreviousCheckout,
        shipment,
        checkExactQuantityAndPriceValuesMinimums,
        cancellingReleasesAllocatedWarehouseStockBackTo1230,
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
