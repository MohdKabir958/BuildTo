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

  /// Language picker heading, shown before any language is chosen, so
  /// it always carries all three languages together.
  static const chooseLanguageAllLanguages =
      'Choose language\nभाषा चुनें\nBhasha chunein';

  /// Retry label for the language picker error, all three languages.
  static const retryAllLanguages = 'Retry / फिर कोशिश करें / Phir try karein';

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
  // Supplier rejection is not a generic cancel: the label must say the order
  // will be refused, while Back only closes the dialog without deciding.
  String get rejectOrder =>
      _pick('Reject order', 'ऑर्डर अस्वीकार करें', 'Order reject karein');
  String get rejectThisOrderQuestion => _pick('Reject this order?',
      'यह ऑर्डर अस्वीकार करें?', 'Ye order reject karein?');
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
  String get savedOrdersSitesRemainSecurely => _pick(
      'Your saved orders and sites remain securely in your account.',
      'आपके सहेजे ऑर्डर और साइट आपके खाते में सुरक्षित रहते हैं।',
      'Aapke save kiye order aur site aapke khate mein surakshit rehte hain.');
  String get cancelThisOrderQuestion => _pick('Cancel this order?',
      'क्या यह ऑर्डर रद्द करें?', 'Kya yah order radd karein?');
  String get onlyEligibleUnpaidOrdersCanBe => _pick(
      'Only eligible unpaid orders can be cancelled here. Active payment sessions must be reconciled first.',
      'यहां केवल योग्य बिना-भुगतान ऑर्डर रद्द हो सकते हैं। चालू पेमेंट सत्र पहले मिलान होने चाहिए।',
      'Yahan keval yogya bina-payment order radd ho sakte hain. Chalu payment session pehle milan hone chahiye.');
  String get closeThisPaymentSessionQuestion => _pick(
      'Close this payment session?',
      'क्या यह पेमेंट सत्र बंद करें?',
      'Kya yah payment session band karein?');
  String get providerWillBeCheckedBeforeCancellation => _pick(
      'The provider will be checked before cancellation.',
      'रद्द करने से पहले प्रदाता की जांच होगी।',
      'Radd karne se pehle provider ki check hogi.');
  String get replaceLostDeliveryCodeQuestion => _pick(
      'Replace lost delivery code?',
      'क्या खोया डिलीवरी कोड बदलें?',
      'Kya khoya delivery code badlein?');
  String get previousCodeWillStopWorking => _pick(
      'The previous code will stop working. You can replace a code one minute after it was issued.',
      'पुराना कोड काम करना बंद कर देगा। कोड जारी होने के एक मिनट बाद आप उसे बदल सकते हैं।',
      'Purana code kaam karna band kar dega. Code jaari hone ke ek minute baad aap use badal sakte hain.');
  String get acceptThisQuotationQuestion => _pick('Accept this quotation?',
      'क्या यह कोटेशन स्वीकार करें?', 'Kya yah quotation sweekar karein?');
  String get reviewMaterialUnitsFreightDelivery => _pick(
      'Review material units, freight and delivery terms before choosing this supplier.',
      'इस दुकानदार को चुनने से पहले सामग्री इकाई, भाड़ा और डिलीवरी शर्तें जांचें।',
      'Is dukaan-daar ko chunne se pehle samagri ikai, bhaada aur delivery shartein check karein.');
  String get cancelThisRequestQuestion => _pick('Cancel this request?',
      'क्या यह अनुरोध रद्द करें?', 'Kya yah anurodh radd karein?');
  String get suppliersWillNoLongerBeAble => _pick(
      'Suppliers will no longer be able to quote.',
      'दुकानदार फिर रेट नहीं दे पाएंगे।',
      'Dukaan-daar phir rate nahi de payenge.');
  String get deleteThisAddressQuestion => _pick(
      'Delete this address?', 'क्या यह पता हटाएं?', 'Kya yah pata hatayein?');
  String get existingOrdersRetainDeliveryDetails => _pick(
      'Existing orders retain their delivery details.',
      'मौजूदा ऑर्डरों में उनकी डिलीवरी जानकारी बनी रहेगी।',
      'Maujooda orderon mein unki delivery jaankari bani rahegi.');
  String get archiveThisProjectQuestion => _pick('Archive this project?',
      'क्या यह प्रोजेक्ट संग्रहित करें?', 'Kya yah project sangrahit karein?');
  String get deactivateThisSiteQuestion => _pick('Deactivate this site?',
      'क्या यह साइट बंद करें?', 'Kya yah site band karein?');
  String get itsSitesPastOrdersPreserved => _pick(
      'Its sites and past orders are preserved. Sites linked to an archived project cannot be selected at checkout.',
      'इसकी साइट और पुराने ऑर्डर सुरक्षित रहेंगे। संग्रहित प्रोजेक्ट से जुड़ी साइट चेकआउट पर नहीं चुनी जा सकतीं।',
      'Iski site aur purane order surakshit rahenge. Sangrahit project se judi site checkout par nahi chuni ja saktin.');
  String get pastOrdersPreservedSiteCheckout => _pick(
      'Past orders are preserved. This site will no longer appear at checkout.',
      'पुराने ऑर्डर सुरक्षित रहेंगे। यह साइट चेकआउट पर फिर नहीं दिखेगी।',
      'Purane order surakshit rahenge. Yah site checkout par phir nahi dikhegi.');
  String get steelAndRebar =>
      _pick('Steel & rebar', 'स्टील और सरिया', 'Steel aur sariya');
  String get plumbingDepartment =>
      _pick('Plumbing', 'प्लंबिंग', 'Plumbing ka kaam');
  String get paintAndFinishes =>
      _pick('Paint & finishes', 'पेंट और फिनिश', 'Paint aur finish');
  String get cementDepartment => _pick('Cement', 'सीमेंट', 'Cement (seement)');
  String get readyMixConcreteDepartment =>
      _pick('Ready-mix concrete', 'तैयार कंक्रीट', 'Taiyaar concrete');
  String get allMaterialsDepartment =>
      _pick('All materials', 'सभी सामग्री', 'Sabhi samagri');
  String get replacementCancelledCaseReference => _pick(
      'Replacement cancelled. Contact Support with this case reference for next steps.',
      'बदली रद्द हो गई। अगले कदम के लिए इस केस नंबर के साथ मदद टीम से संपर्क करें।',
      'Badli cancel ho gayi. Agale kadam ke liye is case number ke saath madad team se sampark karein.');
  String get replacementPlannedOpenShipment => _pick(
      'Replacement planned. Open the assigned shipment to confirm packing.',
      'बदली की योजना बन गई। पैकिंग पक्की करने के लिए दिया गया शिपमेंट खोलें।',
      'Badli ki yojana ban gayi. Packing pakki karne ke liye diya gaya shipment kholein.');
  String get replacementPackedOpenShipment => _pick(
      'Replacement packed. Open the assigned shipment to confirm dispatch.',
      'बदली पैक हो गई। भेजना पक्का करने के लिए दिया गया शिपमेंट खोलें।',
      'Badli pack ho gayi. Bhejna pakka karne ke liye diya gaya shipment kholein.');
  String get replacementOnItsWayFollowStatus => _pick(
      'Replacement on its way. Follow the current shipment status.',
      'बदली रास्ते में है। चालू शिपमेंट स्थिति देखें।',
      'Badli raaste mein hai. Chalu shipment sthiti dekhein.');
  String get replacementDeliveredCheckRecorded => _pick(
      'Replacement delivered. Check the recorded delivery details.',
      'बदली पहुंच गई। दर्ज डिलीवरी जानकारी जांचें।',
      'Badli pahunch gayi. Darj delivery jaankari check karein.');
  String get replacementNeedsFurtherReview => _pick(
      'Replacement needs further review. Check its shipment and contact Support.',
      'बदली की और जांच चाहिए। इसका शिपमेंट देखें और मदद टीम से संपर्क करें।',
      'Badli ki aur check chahiye. Iska shipment dekhein aur madad team se sampark karein.');
  String get replacementStatusUnavailableRefresh => _pick(
      'Replacement status unavailable. Refresh shipments or contact Support with this case reference.',
      'बदली स्थिति नहीं मिली। शिपमेंट फिर देखें या इस केस नंबर के साथ मदद टीम से संपर्क करें।',
      'Badli sthiti nahi mili. Shipment phir dekhein ya is case number ke saath madad team se sampark karein.');
  String get splyzoBuildingNeedsJustNearby => _pick(
      'Splyzo — Your building needs, just nearby.',
      'Splyzo — आपकी निर्माण ज़रूरतें, बिल्कुल पास में।',
      'Splyzo — aapki building ki zarooratein, bilkul paas mein.');
  String get clearFilter =>
      _pick('Clear filter', 'फ़िल्टर हटाएं', 'Filter hatayein');
  String get moreMaterialsExistBeyondList => _pick(
      'More materials exist beyond this list.',
      'इस सूची के अलावा और सामग्री है।',
      'Is list ke alawa aur samagri hai.');
  String get noMaterialsFoundTryAnotherCategory => _pick(
      'No materials found. Try another category or search.',
      'कोई सामग्री नहीं मिली। दूसरी श्रेणी या खोज आज़माएं।',
      'Koi samagri nahi mili. Doosri category ya search try karein.');
  String get publishedCategoriesAppearHere => _pick(
      'Published categories will appear here.',
      'प्रकाशित श्रेणियां यहां दिखेंगी।',
      'Publish ki gayi categories yahan dikhengi.');
  String get allCategories =>
      _pick('All Categories', 'सभी श्रेणियां', 'Sabhi categories');
  String get noMaterialsMatchSearch => _pick(
      'No materials match this search.',
      'इस खोज से कोई सामग्री नहीं मिली।',
      'Is search se koi samagri nahi mili.');
  String get weShowNearbySuppliersAfterChecking => _pick(
      'We can only show nearby suppliers after checking your area.',
      'आपका इलाका जांचने के बाद ही पास के दुकानदार दिखा सकते हैं।',
      'Aapka ilaka check karne ke baad hi paas ke dukaan-daar dikha sakte hain.');
  String get tryAnotherMaterialSupplierNameDelivery => _pick(
      'Try another material, supplier name or delivery address.',
      'दूसरी सामग्री, दुकानदार नाम या डिलीवरी पता आज़माएं।',
      'Doosri samagri, dukaan-daar naam ya delivery pata try karein.');
  String get tryAnotherSizeRequestBulkQuotation => _pick(
      'Try another size or request a bulk quotation.',
      'दूसरा आकार आज़माएं या थोक कोटेशन मांगें।',
      'Doosra size try karein ya bulk quotation mangein.');
  String get browseMaterialsGetStarted => _pick(
      'Browse materials to get started.',
      'शुरू करने के लिए सामग्री देखें।',
      'Shuru karne ke liye samagri dekhein.');
  String get materialsSubtotal =>
      _pick('Materials subtotal', 'सामग्री उप-योग', 'Samagri subtotal');
  String get enterQuantityGreaterThanZero => _pick(
      'Enter a quantity greater than zero.',
      'शून्य से बड़ी मात्रा डालें।',
      'Shunya se badi matra dalein.');
  String get notConfirmed =>
      _pick('Not confirmed', 'पक्का नहीं है', 'Pakka nahi hai');
  String get chooseActiveDeliveryCitySaveSite => _pick(
      'Choose an active delivery city and save your site details.',
      'चालू डिलीवरी शहर चुनें और साइट जानकारी सहेजें।',
      'Chalu delivery sheher chunein aur site jaankari save karein.');
  String get chooseCity =>
      _pick('Choose your city', 'अपना शहर चुनें', 'Apna sheher chunein');
  String get enterArea =>
      _pick('Enter your area', 'अपना इलाका डालें', 'Apna ilaka dalein');
  String get enterValid6DigitPinCode => _pick('Enter a valid 6-digit PIN code',
      'सही 6-अंकों का PIN कोड डालें', 'Sahi 6-ankon ka PIN code dalein');
  String get noMaterialsAvailableRightNow => _pick(
      'No materials available right now.',
      'अभी कोई सामग्री उपलब्ध नहीं है।',
      'Abhi koi samagri uplabdh nahi hai.');
  String get checkAgainLater => _pick(
      'Check again later.', 'बाद में फिर देखें।', 'Baad mein phir dekhein.');
  String get ordersPlacedCartAcceptedQuotationAppear => _pick(
      'Orders placed from your cart or an accepted quotation will appear here.',
      'आपकी टोकरी या माने गए कोटेशन से किए ऑर्डर यहां दिखेंगे।',
      'Aapki tokri ya maane gaye quotation se kiye order yahan dikhenge.');
  String get reviewPaymentAttempts => _pick('Review payment attempts',
      'पेमेंट कोशिशें देखें', 'Payment koshishein dekhein');
  String get paymentHistoryAppearHereAfterPayment => _pick(
      'Payment history will appear here after a payment is attempted.',
      'पेमेंट कोशिश के बाद पेमेंट इतिहास यहां दिखेगा।',
      'Payment koshish ke baad payment history yahan dikhegi.');
  String get shipmentDetailsAppearOnceSupplierCreates => _pick(
      'Shipment details will appear once your supplier creates a shipment.',
      'दुकानदार शिपमेंट बनाएगा तो जानकारी यहां दिखेगी।',
      'Dukaan-daar shipment banayega to jaankari yahan dikhegi.');
  String get supplierIssuedInvoicesCreditNotesAppear => _pick(
      'Your supplier-issued invoices and credit notes will appear here.',
      'दुकानदार के इनवॉइस और क्रेडिट नोट यहां दिखेंगे।',
      'Dukaan-daar ke invoice aur credit note yahan dikhenge.');
  String get taxableAmount =>
      _pick('Taxable amount', 'टैक्स वाली रकम', 'Tax wali rakam');
  String get lineTotal => _pick('Line total', 'लाइन कुल', 'Line total (kul)');
  String get deliveryCharge2 =>
      _pick('Delivery charge', 'डिलीवरी शुल्क', 'Delivery charge (shulk)');
  String get eligibleDeliveredMaterialsSelectedOrderDet => _pick(
      'Eligible delivered materials can be selected from your order details.',
      'योग्य पहुंची सामग्री ऑर्डर जानकारी से चुनी जा सकती है।',
      'Yogya pahunchi samagri order jaankari se chuni ja sakti hai.');
  String get whatWentWrong12Characters => _pick(
      'What went wrong? (12+ characters)',
      'क्या गलत हुआ? (12+ अक्षर)',
      'Kya galat hua? (12+ akshar)');
  String get deliveredSupplierOrder => _pick('Delivered supplier order',
      'पहुंचा दुकानदार ऑर्डर', 'Pahuncha dukaan-daar order');
  String get contactSupportIfNeedHelpPayment => _pick(
      'Contact support if you need help with a payment or return.',
      'पेमेंट या वापसी में मदद चाहिए तो मदद टीम से संपर्क करें।',
      'Payment ya wapsi mein madad chahiye to madad team se sampark karein.');
  String get seeAll2 => _pick('See All', 'सभी देखें', 'Sabhi dekhein');
  String get createMaterialRequestInviteSuppliers => _pick(
      'Create a material request and invite suppliers.',
      'सामग्री अनुरोध बनाएं और दुकानदारों को बुलाएं।',
      'Samagri anurodh banayein aur dukaan-daaron ko bulayein.');
  String get savedDeliveryAddress => _pick(
      'Saved delivery address', 'सहेजा डिलीवरी पता', 'Save kiya delivery pata');
  String get tryDifferentSearch => _pick('Try a different search.',
      'दूसरी खोज आज़माएं।', 'Doosri search try karein.');
  String get invitedSuppliersSubmitPricesDeliveryTerms => _pick(
      'Invited suppliers will submit prices and delivery terms here.',
      'बुलाए गए दुकानदार यहां रेट और डिलीवरी शर्तें देंगे।',
      'Bulaye gaye dukaan-daar yahan rate aur delivery shartein denge.');
  String get enterMaterialName => _pick('Enter a material name.',
      'सामग्री का नाम डालें।', 'Samagri ka naam dalein.');
  String get sizeSpecificationOptional => _pick(
      'Size or specification (optional)',
      'आकार या विवरण (वैकल्पिक)',
      'Size ya detail (optional hai)');
  String get quantityNeededOptional => _pick('Quantity needed (optional)',
      'ज़रूरी मात्रा (वैकल्पिक)', 'Zaroori matra (optional hai)');
  String get additionalNotesOptional => _pick('Additional notes (optional)',
      'अतिरिक्त नोट (वैकल्पिक)', 'Extra note (optional hai)');
  String get tFindMaterialCatalogSendUs => _pick(
      'Can’t find a material in the catalog? Send us a request using Suggest a product above.',
      'कैटलॉग में सामग्री नहीं मिली? ऊपर उत्पाद सुझाएं से अनुरोध भेजें।',
      'Catalog mein samagri nahi mili? Upar product sujhayein se anurodh bhejein.');
  String get saveAddressCheckSupplierCoverageDelivery => _pick(
      'Save an address to check supplier coverage and delivery.',
      'दुकानदार कवरेज और डिलीवरी जांचने के लिए पता सहेजें।',
      'Dukaan-daar coverage aur delivery check karne ke liye pata save karein.');
  String get deliveryCity =>
      _pick('Delivery city', 'डिलीवरी शहर', 'Delivery sheher');
  String get chooseActiveDeliveryCity => _pick('Choose an active delivery city',
      'चालू डिलीवरी शहर चुनें', 'Chalu delivery sheher chunein');
  String get recipientName =>
      _pick('Recipient name', 'प्राप्तकर्ता नाम', 'Paane wale ka naam');
  String get buildingPlotStreet => _pick(
      'Building, plot or street', 'भवन, प्लॉट या गली', 'Bhavan, plot ya gali');
  String get areaLocality =>
      _pick('Area or locality', 'इलाका या मोहल्ला', 'Ilaka ya mohalla');
  String get digitNumber10 =>
      _pick('10-digit number', '10-अंकों का नंबर', '10-ankon ka number');
  String get digitPinCode6 =>
      _pick('6-digit PIN code', '6-अंकों का PIN कोड', '6-ankon ka PIN code');
  String get fieldRequired => _pick('This field is required',
      'यह जानकारी ज़रूरी है', 'Yah jaankari zaroori hai');
  String get enter6DigitPinCode => _pick('Enter a 6-digit PIN code',
      '6-अंकों का PIN कोड डालें', '6-ankon ka PIN code dalein');
  String get enterValid10DigitMobileNumber => _pick(
      'Enter a valid 10-digit mobile number',
      'सही 10-अंकों का मोबाइल नंबर डालें',
      'Sahi 10-ankon ka mobile number dalein');
  String get tapHeartSupplierOfferFindHere => _pick(
      'Tap the heart on a supplier offer to find it here.',
      'यहां पाने के लिए दुकानदार प्रस्ताव पर दिल दबाएं।',
      'Yahan paane ke liye dukaan-daar offer par dil dabayein.');
  String get weReHereWheneverNeedHand => _pick(
      'We’re here whenever you need a hand.',
      'जब भी मदद चाहिए, हम यहां हैं।',
      'Jab bhi madad chahiye, hum yahan hain.');
  String get subject8Characters =>
      _pick('Subject (8+ characters)', 'विषय (8+ अक्षर)', 'Vishay (8+ akshar)');
  String get tellUsHowWeHelp8 => _pick(
      'Tell us how we can help (8+ characters)',
      'बताएं हम कैसे मदद करें (8+ अक्षर)',
      'Batayein hum kaise madad karein (8+ akshar)');
  String get reply => _pick('Your reply', 'आपका जवाब', 'Aapka jawab');
  String get publishedPolicyCouldNotFoundRefresh => _pick(
      'The published policy could not be found. Refresh to check again or contact support for the current terms.',
      'प्रकाशित नीति नहीं मिली। फिर देखें या चालू शर्तों के लिए मदद टीम से संपर्क करें।',
      'Publish ki gayi neeti nahi mili. Phir dekhein ya chalu sharton ke liye madad team se sampark karein.');
  String get keepMaterialsOrganisedBuildLocation => _pick(
      'Keep your materials organised by build or location.',
      'सामग्री निर्माण या जगह के अनुसार रखें।',
      'Samagri building ya jagah ke hisaab se rakhein.');
  String get projectName =>
      _pick('Project name', 'प्रोजेक्ट नाम', 'Project ka naam');
  String get siteName => _pick('Site name', 'साइट नाम', 'Site ka naam');
  String get packSize => _pick('Pack size', 'पैक आकार', 'Pack size (aakaar)');
  String get minimumOrder2 =>
      _pick('Minimum order', 'कम से कम ऑर्डर', 'Kam se kam order');
  String get quantityStep =>
      _pick('Quantity step', 'मात्रा चरण', 'Matra step (charan)');
  String get maximumOrder => _pick(
      'Maximum order', 'ज़्यादा से ज़्यादा ऑर्डर', 'Zyada se zyada order');
  String get notSet => _pick('Not set', 'सेट नहीं है', 'Set nahi hai');
  String get gstRate2 => _pick('GST rate', 'GST दर', 'GST rate (dar)');
  String get gstIncludedPrice => _pick('GST included in price',
      'कीमत में GST शामिल है', 'Keemat mein GST shamil hai');
  String get visibleCustomers => _pick('Visible to customers',
      'ग्राहकों को दिखता है', 'Customeron ko dikhta hai');
  String get usePositiveDecimal3Places => _pick(
      'Use a positive decimal (up to 3 places).',
      'धनात्मक दशमलव डालें (3 स्थान तक)।',
      'Positive decimal dalein (3 jagah tak).');
  String get enterPriceSuchAs315315 => _pick(
      'Enter the price, such as 315 or 315.50.',
      'कीमत डालें, जैसे 315 या 315.50।',
      'Keemat dalein, jaise 315 ya 315.50.');
  String get productName =>
      _pick('Product name', 'उत्पाद नाम', 'Product ka naam');
  String get enterProductName => _pick(
      'Enter the product name.', 'उत्पाद नाम डालें।', 'Product naam dalein.');
  String get useShorterName =>
      _pick('Use a shorter name.', 'छोटा नाम डालें।', 'Chhota naam dalein.');
  String get productCode =>
      _pick('Your product code', 'आपका उत्पाद कोड', 'Aapka product code');
  String get useLettersNumbersDotsDashesUnderscores => _pick(
      'Use letters, numbers, dots, dashes or underscores.',
      'अक्षर, नंबर, बिंदु, डैश या अंडरस्कोर डालें।',
      'Akshar, number, bindu, dash ya underscore dalein.');
  String get price =>
      _pick('Your price (₹)', 'आपकी कीमत (₹)', 'Aapki keemat (₹)');
  String get enterGstRate0100 => _pick('Enter a GST rate from 0 to 100.',
      '0 से 100 तक GST दर डालें।', '0 se 100 tak GST rate dalein.');
  String get unitsPack =>
      _pick('Units per pack', 'प्रति पैक इकाई', 'Har pack mein ikai');
  String get minimumOrderQuantity => _pick('Minimum order quantity',
      'कम से कम ऑर्डर मात्रा', 'Kam se kam order matra');
  String get orderQuantityStep =>
      _pick('Order quantity step', 'ऑर्डर मात्रा चरण', 'Order matra step');
  String get maximumOrderQuantity => _pick('Maximum order quantity',
      'ज़्यादा से ज़्यादा ऑर्डर मात्रा', 'Zyada se zyada order matra');
  String get printedPriceMrp => _pick('Printed price / MRP (₹)',
      'छपी कीमत / MRP (₹)', 'Chhapi keemat / MRP (₹)');
  String get enterRupeesSuchAs399399 => _pick(
      'Enter rupees, such as 399 or 399.50.',
      'रुपये डालें, जैसे 399 या 399.50।',
      'Rupaye dalein, jaise 399 ya 399.50.');
  String get codReceipts =>
      _pick('COD receipts', 'COD प्राप्तियां', 'COD praaptiyaan');
  String get cashReceipts =>
      _pick('Cash receipts', 'नकद प्राप्तियां', 'Nakad praaptiyaan');
  String get systemMovement =>
      _pick('System movement', 'सिस्टम बदलाव', 'System badlav');
  String get unknownListing =>
      _pick('Unknown listing', 'अज्ञात सूची', 'Agyaat listing');
  String get enterQuantityGreaterThanZero3 => _pick(
      'Enter a quantity greater than zero (up to 3 decimal places).',
      'शून्य से बड़ी मात्रा डालें (3 दशमलव स्थान तक)।',
      'Shunya se badi matra dalein (3 decimal jagah tak).');
  String get use3100LowercaseLettersNumbers => _pick(
      'Use 3–100 lowercase letters, numbers and hyphens.',
      '3–100 छोटे अक्षर, नंबर और हाइफ़न डालें।',
      '3–100 chhote akshar, number aur hyphen dalein.');
  String get enterMobileNumber => _pick('Enter your mobile number.',
      'अपना मोबाइल नंबर डालें।', 'Apna mobile number dalein.');
  String get enterValidMobileNumberSuchAs => _pick(
      'Enter a valid mobile number, such as 9876543210.',
      'सही मोबाइल नंबर डालें, जैसे 9876543210।',
      'Sahi mobile number dalein, jaise 9876543210.');
  String get gstinNotAllowedUnregisteredExemptBusinesse => _pick(
      'GSTIN is not allowed for unregistered or exempt businesses.',
      'अपंजीकृत या छूट वाले व्यवसाय के लिए GSTIN नहीं चलेगा।',
      'Apanjeekrit ya chhoot wale vyapaar ke liye GSTIN nahi chalega.');
  String get enterValid15CharacterGstin => _pick(
      'Enter a valid 15-character GSTIN.',
      'सही 15-अक्षरों का GSTIN डालें।',
      'Sahi 15-aksharon ka GSTIN dalein.');
  String get registrationWasSubmitted => _pick(
      'Your registration was submitted.',
      'आपका पंजीकरण भेजा गया।',
      'Aapka panjeekaran bheja gaya.');
  String get splyzoVerifiesDocuments => _pick(
      'Splyzo verifies your documents.',
      'Splyzo आपके दस्तावेज़ जांचता है।',
      'Splyzo aapke kagzaat check karta hai.');
  String get approvedSupplierReceivesBusinessAccess => _pick(
      'Only an approved supplier receives business access.',
      'केवल मंज़ूर दुकानदार को व्यापार पहुंच मिलती है।',
      'Keval manzoor dukaan-daar ko vyapaar pahunch milti hai.');
  String get legalName2 => _pick('Legal name', 'कानूनी नाम', 'Kanooni naam');
  String get progress => _pick('In progress', 'चल रहा है', 'Chal raha hai');
  String get quantityExceedsOrder => _pick('Quantity exceeds the order.',
      'मात्रा ऑर्डर से ज़्यादा है।', 'Matra order se zyada hai.');
  String get weCouldNotConfirmDeliveryClose => _pick(
      'We could not confirm this delivery. Close and check the delivery list before trying again.',
      'यह डिलीवरी पक्की नहीं हो सकी। बंद करके डिलीवरी सूची देखें, फिर कोशिश करें।',
      'Yah delivery pakki nahi ho saki. Band karke delivery list dekhein, phir try karein.');
  String get checkQuantityAvailableStockThenTry => _pick(
      'Check the quantity and available stock, then try again.',
      'मात्रा और उपलब्ध स्टॉक जांचें, फिर कोशिश करें।',
      'Matra aur uplabdh stock check karein, phir try karein.');
  String get verificationFailedExpiredLockedUseValid => _pick(
      'Verification failed, expired or locked. Use a valid customer-issued code. Never guess.',
      'जांच असफल, समय खत्म या बंद है। ग्राहक का सही कोड डालें। अंदाज़ा न लगाएं।',
      'Check fail, samay khatm ya band hai. Customer ka sahi code dalein. Andaaza na lagayein.');
  String get brandOptional =>
      _pick('Brand (optional)', 'ब्रांड (वैकल्पिक)', 'Brand (optional hai)');
  String get use3000Characters => _pick('Use up to 3000 characters.',
      '3000 अक्षरों तक डालें।', '3000 aksharon tak dalein.');
  String get newLabel => _pick('New', 'नया', 'Naya');
  String get closed => _pick('Closed', 'बंद', 'Band');
  String get mrp =>
      _pick('MRP (₹)', 'MRP छपी कीमत (₹)', 'MRP (₹) chhapi keemat');
  String get onlyDeliveredSupplierOrdersReviewed => _pick(
      'Only delivered supplier orders that have not been reviewed can be reviewed.',
      'केवल पहुंचे दुकानदार ऑर्डर जिनकी समीक्षा नहीं हुई, उनकी समीक्षा हो सकती है।',
      'Keval pahunche dukaan-daar order jinki review nahi hui, unki review ho sakti hai.');
  String get priceUnavailable =>
      _pick('Price unavailable', 'रेट अभी नहीं मिला', 'Rate abhi nahi mila');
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
      'PLANNED' => _pick('Planned', 'तैयारी बाकी है', 'Taiyaari baaki hai'),
      'REVISED' => _pick('Revised', 'रेट बदल दिया', 'Rate badal diya'),
      'WITHDRAWN' => _pick('Withdrawn', 'वापस ले लिया', 'Wapas le liya'),
      'SUSPENDED' => _pick('Suspended', 'रोक दिया गया', 'Rok diya gaya'),
      'PUBLISHED' => _pick('Published', 'दिख रहा है', 'Dikh raha hai'),
      'HIDDEN' => _pick('Hidden', 'छिपा दिया', 'Chhupa diya'),
      'IN_TRANSIT' => _pick('In transit', 'रास्ते में है', 'Raaste mein hai'),
      'RECEIVED' => _pick('Received', 'मिल गया', 'Mil gaya'),
      'ASSIGNED' =>
        _pick('Support is on it', 'मदद टीम लगी है', 'Madad team lagi hai'),
      'WAITING_SUPPORT' || 'WAITING_FOR_SUPPORT' => _pick(
          'Waiting for support', 'मदद का इंतज़ार है', 'Madad ka intezaar hai'),
      'WAITING_FOR_CUSTOMER' =>
        _pick('Your reply needed', 'आपका जवाब चाहिए', 'Aapka jawab chahiye'),
      'PARTIALLY_ACCEPTED' =>
        _pick('Part accepted', 'कुछ मान लिया', 'Kuch maan liya'),
      'REFUND_PENDING' =>
        _pick('Refund pending', 'पैसे वापसी बाकी है', 'Refund baaki hai'),
      'REFUNDED' => _pick('Refunded', 'पैसे वापस हो गए', 'Paise wapas ho gaye'),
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

  /// Human words for a supplier team role code. Raw enum/API role names
  /// (OWNER, fulfillment, ...) must never reach the screen.
  String roleNameLabel(String role) => switch (role.trim().toLowerCase()) {
        'owner' => _pick('Shop owner', 'दुकान मालिक', 'Dukaan malik'),
        'manager' => _pick('Manager', 'मैनेजर', 'Manager (prabandhak)'),
        'catalog' => _pick('Product team', 'प्रोडक्ट टीम', 'Product wali team'),
        'inventory' => _pick('Stock team', 'स्टॉक टीम', 'Stock wali team'),
        'fulfillment' =>
          _pick('Delivery team', 'डिलीवरी टीम', 'Delivery wali team'),
        'finance' => _pick('Payment team', 'पेमेंट टीम', 'Payment wali team'),
        'viewer' =>
          _pick('Only viewing', 'सिर्फ देख सकते हैं', 'Sirf dekh sakte hain'),
        'admin' => _pick('Admin', 'एडमिन', 'Admin (prabandhak)'),
        'customer' => _pick('Customer', 'ग्राहक', 'Customer (graahak)'),
        'supplier' => _pick('Supplier', 'सप्लायर', 'Supplier (dukaan-daar)'),
        _ => _pick('Team member', 'टीम सदस्य', 'Team ke sadasya'),
      };

  /// Support topic values are sent to the server in English; only the
  /// words on screen change with language.
  String supportTopicLabel(String topic) =>
      switch (topic.trim().toLowerCase()) {
        'order issue' =>
          _pick('Order issue', 'ऑर्डर की समस्या', 'Order ki problem'),
        'refund request' =>
          _pick('Refund request', 'पैसे वापसी की मांग', 'Refund ki maang'),
        'missing or damaged items' => _pick('Missing or damaged items',
            'सामान कम या टूटा है', 'Samaan kam ya toota hai'),
        'delivery issue' =>
          _pick('Delivery issue', 'डिलीवरी की समस्या', 'Delivery ki problem'),
        'account help' =>
          _pick('Account help', 'खाते में मदद', 'Account mein madad'),
        'payment issue' =>
          _pick('Payment issue', 'पेमेंट की समस्या', 'Payment ki problem'),
        'account issue' =>
          _pick('Account issue', 'खाते की समस्या', 'Khate ki problem'),
        'other' => _pick('Other', 'अन्य', 'Doosra'),
        // Unknown/new server topic: generic localized label, never the
        // raw English subject in Hindi/Hinglish.
        _ => _pick('Help request', 'मदद की मांग', 'Madad ki maang'),
      };

  String shipmentStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'planned' => _pick('Planned', 'तैयारी बाकी है', 'Taiyaari baaki hai'),
        'packed' => _pick('Packed', 'पैक हो गया', 'Pack ho gaya'),
        'dispatched' => _pick('Dispatched', 'भेज दिया', 'Bhej diya'),
        'outfordelivery' || 'out_for_delivery' => _pick('Out for delivery',
            'डिलीवरी के लिए निकला', 'Delivery ke liye nikla'),
        'partiallydelivered' || 'partially_delivered' => _pick(
            'Partially delivered',
            'कुछ सामान पहुंच गया',
            'Kuch samaan pahunch gaya'),
        'delivered' => _pick('Delivered', 'पहुंच गया', 'Pahunch gaya'),
        'failed' =>
          _pick('Delivery failed', 'डिलीवरी नहीं हुई', 'Delivery nahi hui'),
        'returned' => _pick('Returned', 'वापस आ गया', 'Wapas aa gaya'),
        'cancelled' => _pick('Cancelled', 'रद्द हो गया', 'Cancel ho gaya'),
        _ => statusLabel(status),
      };

  String quoteStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'draft' => _pick('Draft', 'अभी नहीं भेजा', 'Abhi nahi bheja'),
        'submitted' => _pick('Submitted', 'भेज दिया', 'Bhej diya'),
        'revised' => _pick('Revised', 'रेट बदल दिया', 'Rate badal diya'),
        'accepted' => _pick('Awarded by customer', 'ग्राहक ने चुन लिया',
            'Customer ne chun liya'),
        'rejected' => _pick('Not selected', 'चुना नहीं गया', 'Chuna nahi gaya'),
        'withdrawn' => _pick('Withdrawn', 'वापस ले लिया', 'Wapas le liya'),
        'expired' => _pick('Expired', 'समय खत्म', 'Samay khatam'),
        _ => statusLabel(status),
      };

  String dashboardOrderStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'pendingacceptance' || 'pending_acceptance' => _pick(
            'Awaiting acceptance',
            'स्वीकार करना बाकी है',
            'Accept karna baaki hai'),
        'confirmed' => _pick('Confirmed', 'पक्का हो गया', 'Pakka ho gaya'),
        'packing' => _pick('Packing', 'पैक हो रहा है', 'Pack ho raha hai'),
        'ready' => _pick('Ready to dispatch', 'भेजने के लिए तैयार',
            'Bhejne ke liye taiyaar'),
        'dispatched' => _pick('Dispatched', 'भेज दिया', 'Bhej diya'),
        'partiallydelivered' || 'partially_delivered' => _pick(
            'Partially delivered',
            'कुछ सामान पहुंच गया',
            'Kuch samaan pahunch gaya'),
        'delivered' => _pick('Delivered', 'पहुंच गया', 'Pahunch gaya'),
        'cancelled' => _pick('Cancelled', 'रद्द हो गया', 'Cancel ho gaya'),
        'rejected' => _pick('Rejected', 'मना कर दिया', 'Mana kar diya'),
        _ => statusLabel(status),
      };

  String catalogListingStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'draft' => _pick('Draft', 'अभी नहीं भेजा', 'Abhi nahi bheja'),
        'pending' =>
          _pick('Under review', 'जांच चल रही है', 'Check chal raha hai'),
        'approved' => _pick('Approved', 'मंज़ूर हो गया', 'Manzoor ho gaya'),
        'rejected' =>
          _pick('Changes requested', 'बदलाव मांगा गया', 'Badlav manga gaya'),
        'suspended' => _pick('Suspended', 'रोक दिया गया', 'Rok diya gaya'),
        'archived' => _pick('Archived', 'पुराना कर दिया', 'Purana kar diya'),
        _ => statusLabel(status),
      };

  String returnStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'requested' => _pick('Requested', 'मांग भेजी', 'Maang bheji'),
        'underreview' || 'under_review' => _pick('Under independent review',
            'जांच चल रही है', 'Check chal raha hai'),
        'approved' =>
          _pick('Approved for return', 'वापसी मंज़ूर है', 'Wapsi manzoor hai'),
        'rejected' => _pick('Rejected', 'मना कर दिया', 'Mana kar diya'),
        'intransit' ||
        'in_transit' =>
          _pick('In transit', 'रास्ते में है', 'Raaste mein hai'),
        'received' =>
          _pick('Physically received', 'सामान मिल गया', 'Samaan mil gaya'),
        'resolved' => _pick('Resolved', 'हो गया', 'Ho gaya'),
        'cancelled' => _pick('Cancelled', 'रद्द हो गया', 'Cancel ho gaya'),
        _ => statusLabel(status),
      };

  String reviewStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'pending' =>
          _pick('Awaiting moderation', 'जांच बाकी है', 'Check baaki hai'),
        'published' => _pick('Published', 'दिख रहा है', 'Dikh raha hai'),
        'hidden' => _pick('Hidden', 'छिपा दिया', 'Chhupa diya'),
        'rejected' =>
          _pick('Not published', 'नहीं दिखाया गया', 'Nahi dikhaya gaya'),
        _ => statusLabel(status),
      };

  String evidenceTypeTitle(String type) => switch (type.trim().toLowerCase()) {
        'businessregistration' || 'business_registration' => _pick(
            'Business registration certificate',
            'दुकान रजिस्ट्रेशन कागज़',
            'Dukaan registration kagaz'),
        'gstcertificate' || 'gst_certificate' => _pick(
            'GST registration certificate',
            'GST रजिस्ट्रेशन कागज़',
            'GST registration kagaz'),
        _ => _pick('Shop document', 'दुकान का कागज़', 'Dukaan ka kagaz'),
      };

  String suggestionStatusLabel(String status) =>
      switch (status.trim().toUpperCase()) {
        'NEW' => _pick('Received', 'मिल गया', 'Mil gaya'),
        'UNDER_REVIEW' =>
          _pick('Under review', 'जांच चल रही है', 'Check chal raha hai'),
        'SOURCED' =>
          _pick('Product found', 'प्रोडक्ट मिल गया', 'Product mil gaya'),
        'DECLINED' =>
          _pick('Unable to source', 'सामान नहीं मिला', 'Samaan nahi mila'),
        'DUPLICATE' =>
          _pick('Already reviewed', 'पहले जांचा गया', 'Pehle check kiya gaya'),
        _ =>
          _pick('Status unavailable', 'स्थिति नहीं मिली', 'Status nahi mila'),
      };

  String paymentStatusLabel(String status, String orderStatus) =>
      switch (status.trim().toUpperCase()) {
        'NOT_STARTED' => orderStatus.trim().toUpperCase() == 'CANCELLED'
            ? _pick('No payment made', 'पेमेंट नहीं हुआ', 'Payment nahi hua')
            : _pick('Payment required', 'पेमेंट करना है', 'Payment karna hai'),
        'NOT_CAPTURED' => _pick('Payment not completed', 'पेमेंट पूरा नहीं हुआ',
            'Payment pura nahi hua'),
        'PENDING' || 'AUTHORIZED' => _pick('Payment being verified',
            'पेमेंट जांच चल रही है', 'Payment check chal raha hai'),
        'CAPTURED_NEEDS_REVIEW' => _pick('Payment under review',
            'पेमेंट जांच में है', 'Payment check mein hai'),
        'CAPTURED' => _pick('Paid', 'पेमेंट हो गया', 'Payment ho gaya'),
        'COD_DUE' => codTitle,
        'COD_RECORDED_UNVERIFIED' => _pick('Cash payment being verified',
            'कैश पेमेंट जांच चल रही है', 'Cash payment check chal raha hai'),
        'COD_VERIFIED' => _pick('Cash payment confirmed', 'कैश पेमेंट पक्का है',
            'Cash payment pakka hai'),
        '' => _pick('Payment status unavailable', 'पेमेंट स्थिति नहीं मिली',
            'Payment status nahi mila'),
        _ => statusLabel(status),
      };

  String paymentMethodLabel(String method) =>
      switch (method.trim().toUpperCase()) {
        'COD' || 'CASH_ON_DELIVERY' => codTitle,
        'CASH' => _pick('Cash', 'कैश', 'Cash (nakad)'),
        'UPI' => _pick('UPI payment', 'UPI पेमेंट', 'UPI se payment'),
        'CARD' => _pick('Card payment', 'कार्ड पेमेंट', 'Card se payment'),
        'NETBANKING' ||
        'NET_BANKING' =>
          _pick('Bank payment', 'बैंक पेमेंट', 'Bank se payment'),
        'WALLET' =>
          _pick('Wallet payment', 'वॉलेट पेमेंट', 'Wallet se payment'),
        'RAZORPAY' =>
          _pick('Online payment', 'ऑनलाइन पेमेंट', 'Online payment karein'),
        '' => _pick('Payment method unavailable', 'पेमेंट तरीका नहीं मिला',
            'Payment tareeka nahi mila'),
        _ => statusLabel(method),
      };

  /// Specification key fallback when the server sends no label for it.
  String specKeyLabel(String key) => switch (key.trim().toLowerCase()) {
        'brand' => _pick('Brand', 'ब्रांड', 'Brand ka naam'),
        'size' => _pick('Size', 'आकार', 'Size (aakaar)'),
        'weight' => _pick('Weight', 'वज़न', 'Wazan'),
        'length' => _pick('Length', 'लंबाई', 'Lambai'),
        'width' => _pick('Width', 'चौड़ाई', 'Chaudai'),
        'height' => _pick('Height', 'ऊंचाई', 'Unchai'),
        'thickness' => _pick('Thickness', 'मोटाई', 'Motai'),
        'grade' => _pick('Grade', 'ग्रेड', 'Grade (shreni)'),
        'colour' || 'color' => _pick('Colour', 'रंग', 'Rang'),
        'material' => _pick('Material', 'सामान', 'Samaan'),
        'unit' => _pick('Unit', 'इकाई', 'Ikai'),
        'packsize' ||
        'pack_size' =>
          _pick('Pack size', 'पैक आकार', 'Pack size (aakaar)'),
        _ => language == SplyzoLanguage.english
            ? key
                .replaceAll('_', ' ')
                .split(' ')
                .map((w) =>
                    w.isEmpty ? w : '${w[0].toUpperCase()}${w.substring(1)}')
                .join(' ')
            : _pick('Detail', 'जानकारी', 'Jaankari'),
      };

  String stockDirectionLabel(String direction) =>
      switch (direction.trim().toLowerCase()) {
        'add' => addStock,
        'damaged' => removeDamagedStock,
        'correctadd' => correctStockIncrease,
        'correctremove' => correctStockDecrease,
        _ => addStock,
      };

  String applicationStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'draft' => _pick('Draft', 'अधूरा', 'Adhoora'),
        'pending' => _pick('Pending review', 'जांच बाकी है', 'Check baaki hai'),
        'underreview' =>
          _pick('Under review', 'जांच चल रही है', 'Check chal rahi hai'),
        'changesrequested' =>
          _pick('Changes needed', 'सुधार चाहिए', 'Sudhaar chahiye'),
        'approved' => _pick('Approved', 'मंज़ूर', 'Manzoor'),
        'rejected' => _pick('Rejected', 'मना हो गया', 'Mana ho gaya'),
        'suspended' => _pick('Suspended', 'बंद किया गया', 'Band kiya gaya'),
        _ => statusLabel(status),
      };

  String evidenceStatusLabel(String status) =>
      switch (status.trim().toLowerCase()) {
        'verified' => _pick('Verified', 'जांचा गया', 'Check ho gaya'),
        'rejected' => _pick('Rejected', 'मना हो गया', 'Mana ho gaya'),
        'expired' => _pick('Expired', 'समय खत्म', 'Samay khatm'),
        'uploaded' => _pick('Received', 'मिल गया', 'Mil gaya'),
        'pending' => _pick('Pending', 'बाकी है', 'Baaki hai'),
        'reviewed' => _pick('Reviewed', 'देख लिया', 'Dekh liya'),
        _ => _pick('Not attached', 'नहीं लगा है', 'Nahi laga hai'),
      };

  String storeStatusLabel(String status) =>
      switch (status.trim().toUpperCase()) {
        'OPEN' => openNow,
        'CLOSED' => _pick('Closed now', 'अभी बंद है', 'Abhi band hai'),
        _ => _pick('Opening hours not confirmed', 'खुलने का समय पक्का नहीं है',
            'Khulne ka samay pakka nahi hai'),
      };

  String supplierStockStatusLabel(String status) =>
      switch (status.trim().toUpperCase()) {
        'SUFFICIENT' => _pick('Some materials in stock',
            'कुछ सामग्री स्टॉक में है', 'Kuch samagri stock mein hai'),
        'OUT_OF_STOCK' => _pick(
            'Materials currently out of stock',
            'सामग्री अभी स्टॉक में नहीं है',
            'Samagri abhi stock mein nahi hai'),
        _ => _pick('Stock not confirmed', 'स्टॉक पक्का नहीं है',
            'Stock pakka nahi hai'),
      };

  String shipmentStageLabel(String stage) =>
      switch (stage.trim().toLowerCase()) {
        'pack' => _pick('Pack', 'पैक करें', 'Pack karein'),
        'dispatch' => _pick('Dispatch', 'भेजें', 'Bhejein'),
        'out-for-delivery' => _pick('Mark out for delivery',
            'डिलीवरी के लिए निकला दिखाएं', 'Delivery ke liye nikla dikhayein'),
        _ => _pick('Change shipment', 'शिपमेंट बदलें', 'Shipment badlein'),
      };

  String kStatusLabel(String status) => switch (status.trim().toLowerCase()) {
        'placed' => _pick('Placed', 'ऑर्डर मिल गया', 'Order mil gaya'),
        'accepted' => _pick('Accepted', 'मान लिया', 'Maan liya'),
        'preparing' =>
          _pick('Preparing', 'तैयार हो रहा है', 'Taiyaar ho raha hai'),
        'ready' => _pick('Ready', 'तैयार है', 'Taiyaar hai'),
        'pickedup' ||
        'picked_up' =>
          _pick('On the way', 'रास्ते में है', 'Raaste mein hai'),
        'atgate' ||
        'at_gate' =>
          _pick('At your door', 'आपके दरवाज़े पर', 'Aapke darwaze par'),
        'delivered' => _pick('Delivered', 'पहुंच गया', 'Pahunch gaya'),
        'cancelled' => _pick('Cancelled', 'रद्द हो गया', 'Cancel ho gaya'),
        _ => statusLabel(status),
      };

  String get cartPriceCouldNotBeReadRefresh => _pick(
      'A cart price could not be read. Refresh your cart before checkout.',
      'कार्ट की कीमत नहीं पढ़ी जा सकी। पेमेंट से पहले कार्ट फिर देखें।',
      'Cart ki keemat nahi padhi ja saki. Payment se pehle cart phir dekhein.');
  String get cartQuantityCouldNotBeReadRefresh => _pick(
      'A cart quantity could not be read. Refresh your cart.',
      'कार्ट की मात्रा नहीं पढ़ी जा सकी। कार्ट फिर देखें।',
      'Cart ki matra nahi padhi ja saki. Cart phir dekhein.');
  String get newerListingVersionExistsCloseAndRefresh => _pick(
      'A newer listing version exists. Close and refresh before editing pricing.',
      'नया लिस्टिंग वर्शन है। कीमत बदलने से पहले बंद करके फिर देखें।',
      'Naya listing version hai. Keemat badalne se pehle band karke phir dekhein.');
  String get newerVersionExistsCloseAndRefreshListing => _pick(
      'A newer version exists. Close and refresh the listing before submitting.',
      'नया वर्शन है। जमा करने से पहले लिस्टिंग बंद करके फिर देखें।',
      'Naya version hai. Jama karne se pehle listing band karke phir dekhein.');
  String get selectedDealCouldNotBeVerifiedOpen => _pick(
      'A selected deal could not be verified. Open deals again.',
      'चुनी हुई डील जांची नहीं जा सकी। डील फिर खोलें।',
      'Chuni hui deal check nahi ho saki. Deal phir kholein.');
  String get acceptSupplierOrder => _pick('Accept supplier order?',
      'सप्लायर ऑर्डर स्वीकार करें?', 'Supplier order accept karein?');
  String get accessIsHiddenHereNativeSignOut => _pick(
      'Access is hidden here. Native sign-out could not be confirmed; retry or close the app.',
      'यहां एक्सेस छिपा दिया गया है। लॉग आउट की पुष्टि नहीं हुई; फिर कोशिश करें या ऐप बंद करें।',
      'Yahan access chhupa diya gaya hai. Log out confirm nahi hua; phir try karein ya app band karein.');
  String get actionNotConfirmedRefreshBeforeRetrying => _pick(
      'Action not confirmed. Refresh before retrying.',
      'काम की पुष्टि नहीं हुई। फिर कोशिश से पहले पेज फिर देखें।',
      'Kaam confirm nahi hua. Phir try se pehle page refresh karein.');
  String get actionWasNotConfirmedRefreshServerRecords => _pick(
      'Action was not confirmed. Refresh the server records.',
      'काम पक्का नहीं हुआ। सर्वर रिकॉर्ड फिर देखें।',
      'Kaam pakka nahi hua. Server record phir dekhein.');
  String get addMaterialsSelectAddressAndInviteSuppliers => _pick(
      'Add materials, select an address and invite suppliers.',
      'मैटेरियल जोड़ें, पता चुनें और सप्लायर बुलाएं।',
      'Material jodein, pata chunein aur supplier bulayein.');
  String get afterAddingWarehouseTurnItOnBefore => _pick(
      'After adding a warehouse, turn it on before adding stock.',
      'गोदाम जोड़ने के बाद, स्टॉक डालने से पहले उसे चालू करें।',
      'Godam jodne ke baad, stock daalne se pehle use chalu karein.');
  String get anyUnpaidProvisionalOrderWillBeCancelled => _pick(
      'Any unpaid provisional order will be cancelled. A funded order cannot be reopened. You will need to accept the revised quotation again.',
      'बिना पेमेंट वाला अस्थायी ऑर्डर रद्द हो जाएगा। पेमेंट वाला ऑर्डर फिर नहीं खुल सकता। बदला हुआ रेट आपको फिर स्वीकार करना होगा।',
      'Bina payment wala asthayi order cancel ho jayega. Payment wala order phir nahi khul sakta. Badla hua rate aapko phir accept karna hoga.');
  String get areaSettingsChangedRefreshAndTryAgain => _pick(
      'Area settings changed. Refresh and try again.',
      'इलाका सेटिंग बदल गई। फिर देखकर कोशिश करें।',
      'Ilaaka setting badal gayi. Phir dekhkar try karein.');
  String get askBackendToIssue => _pick('Ask backend to issue',
      'सर्वर से जारी करने को कहें', 'Server se jaari karne ko kahein');
  String get askCustomerToIssueFreshOtpFrom => _pick(
      'Ask the customer to issue a fresh OTP from their own order. Never generate it here. OTP expires after five minutes.',
      'ग्राहक से अपने ऑर्डर से नया OTP बनाने को कहें। यहां कभी OTP न बनाएं। OTP पांच मिनट में खत्म हो जाता है।',
      'Customer se apne order se naya OTP banane ko kahein. Yahan kabhi OTP na banayein. OTP paanch minute mein khatam ho jata hai.');
  String get availabilityAndDeliveryPromises => _pick(
      'Availability and delivery promises',
      'उपलब्धता और डिलीवरी के वादे',
      'Uplabdhata aur delivery ke vaade');
  String get backToMore =>
      _pick('Back to More', 'और पर वापस जाएं', 'Aur par wapas jayein');
  String get backendRejectedTransitionPaymentCodSelectionCommitted => _pick(
      'Backend rejected the transition. Payment, COD selection, committed stock or order status may have changed.',
      'सर्वर ने यह बदलाव नहीं माना। पेमेंट, COD चुनाव, रखा स्टॉक या ऑर्डर की स्थिति बदल गई होगी।',
      'Server ne ye badlav nahi mana. Payment, COD chunav, rakha stock ya order ki sthiti badal gayi hogi.');
  String get backendStateConflictPaymentTaxRegistrationOr => _pick(
      'Backend state conflict. Payment, tax registration or return approval may be incomplete.',
      'सर्वर स्थिति टकरा रही है। पेमेंट, टैक्स रजिस्ट्रेशन या वापसी मंज़ूरी अधूरी होगी।',
      'Server sthiti takra rahi hai. Payment, tax registration ya wapsi manzoori adhoori hogi.');
  String get cancelShipment => _pick(
      'Cancel shipment?', 'शिपमेंट रद्द करें?', 'Shipment cancel karein?');
  String get cannotReachSplyzoPreviousListingDataHas => _pick(
      'Cannot reach Splyzo. Previous listing data has been hidden.',
      'Splyzo तक नहीं पहुंच सके। पिछली लिस्टिंग जानकारी छिपा दी गई है।',
      'Splyzo tak nahi pahunch sake. Pichhli listing jaankari chhupa di gayi hai.');
  String get cannotSubmitThisListingVerifyProductAnd => _pick(
      'Cannot submit this listing. Verify the product and try again.',
      'यह लिस्टिंग जमा नहीं हो सकती। प्रोडक्ट जांचकर फिर कोशिश करें।',
      'Ye listing jama nahi ho sakti. Product check karke phir try karein.');
  String get checkAndAcceptCurrentDeliveryWindows => _pick(
      'Check and accept the current delivery windows.',
      'मौजूदा डिलीवरी समय देखें और स्वीकार करें।',
      'Maujuda delivery samay dekhein aur accept karein.');
  String get checkExactRupeeAmountsAndSelectedArea => _pick(
      'Check exact rupee amounts and selected area.',
      'सही रुपये रकम और चुना इलाका जांचें।',
      'Sahi rupaye rakam aur chuna ilaaka check karein.');
  String get checkStockChange => _pick(
      'Check stock change', 'स्टॉक बदलाव जांचें', 'Stock badlav check karein');
  String get checkExactQuantityWarehouseAndFormDetails => _pick(
      'Check the exact quantity, warehouse and form details.',
      'सही मात्रा, गोदाम और फॉर्म की जानकारी जांचें।',
      'Sahi matra, godam aur form ki jaankari check karein.');
  String get checkHighlightedFieldsIncludingProductDetailsAnd => _pick(
      'Check the highlighted fields, including product details and price.',
      'निशान वाले खाने जांचें, प्रोडक्ट जानकारी और कीमत समेत।',
      'Nishan wale khane check karein, product jaankari aur keemat samet.');
  String get checkHighlightedFields => _pick('Check the highlighted fields.',
      'निशान वाले खाने जांचें।', 'Nishan wale khane check karein.');
  String get checkMaterialsAndConfirmActualAcceptedQuantities => _pick(
      'Check the materials and confirm the actual accepted quantities and rejection reasons before sharing this code. All rejected means failed handover, not delivery.',
      'यह कोड देने से पहले मैटेरियल जांचें और असली स्वीकार मात्रा व रिजेक्ट कारण पक्का करें। सब रिजेक्ट मतलब हैंडओवर फेल, डिलीवरी नहीं।',
      'Ye code dene se pehle material check karein aur asli accept matra va reject kaaran pakka karein. Sab reject matlab handover fail, delivery nahi.');
  String get checkPriceGstAndOrderQuantities => _pick(
      'Check the price, GST, and order quantities.',
      'कीमत, GST और ऑर्डर मात्रा जांचें।',
      'Keemat, GST aur order matra check karein.');
  String get checkReceiptReferenceAndEnteredDetails => _pick(
      'Check the receipt reference and entered details.',
      'रसीद संदर्भ और लिखी जानकारी जांचें।',
      'Raseed sandarbh aur likhi jaankari check karein.');
  String get checkRejectionReasonAndTryAgain => _pick(
      'Check the rejection reason and try again.',
      'रिजेक्ट का कारण जांचें और फिर कोशिश करें।',
      'Reject ka kaaran check karein aur phir try karein.');
  String get checkTimeWindowsDatesQuantitiesAndDelivery => _pick(
      'Check time windows, dates, quantities and delivery ranges.',
      'समय, तारीख, मात्रा और डिलीवरी रेंज जांचें।',
      'Samay, tareekh, matra aur delivery range check karein.');
  String get checkYourPreviousOrderBeforePlacingAnother => _pick(
      'Check your previous order before placing another.',
      'दूसरा ऑर्डर देने से पहले पिछला ऑर्डर जांचें।',
      'Doosra order dene se pehle pichhla order check karein.');
  String get checkingYourSignInYourUnsavedChanges => _pick(
      'Checking your sign-in. Your unsaved changes are kept here.',
      'आपका लॉगिन जांचा जा रहा है। आपके बिना सेव बदलाव यहीं रखे हैं।',
      'Aapka login check ho raha hai. Aapke bina save badlav yahin rakhe hain.');
  String get checkoutCouldNotBeVerifiedCheckLatest => _pick(
      'Checkout could not be verified. Check the latest price.',
      'चेकआउट जांचा नहीं जा सका। ताज़ा कीमत देखें।',
      'Checkout check nahi ho saka. Taaza keemat dekhein.');
  String get checkoutIsTemporarilyUnavailableYourCartIs => _pick(
      'Checkout is temporarily unavailable. Your cart is saved.',
      'चेकआउट कुछ समय के लिए बंद है। आपका कार्ट सेव है।',
      'Checkout kuch samay ke liye band hai. Aapka cart save hai.');
  String get chooseJpegPngOrPdf => _pick('Choose a JPEG, PNG or PDF.',
      'JPEG, PNG या PDF चुनें।', 'JPEG, PNG ya PDF chunein.');
  String get chooseCategorySuchAsCementOrSteel => _pick(
      'Choose a category, such as cement or steel.',
      'कैटेगरी चुनें, जैसे सीमेंट या स्टील।',
      'Category chunein, jaise cement ya steel.');
  String get chooseFileSmallerThan10Mib => _pick(
      'Choose a file smaller than 10 MiB.',
      '10 MiB से छोटी फाइल चुनें।',
      '10 MiB se chhoti file chunein.');
  String get chooseFileUpTo10Mb => _pick('Choose a file up to 10 MB.',
      '10 MB तक की फाइल चुनें।', '10 MB tak ki file chunein.');
  String get chooseProductAndCorrectWarehouseS => _pick(
      'Choose a product and the correct warehouse(s).',
      'प्रोडक्ट और सही गोदाम चुनें।',
      'Product aur sahi godam chunein.');
  String get chooseValidPdfJpegOrPngUp => _pick(
      'Choose a valid PDF, JPEG or PNG up to 10 MB.',
      '10 MB तक की सही PDF, JPEG या PNG चुनें।',
      '10 MB tak ki sahi PDF, JPEG ya PNG chunein.');
  String get chooseUnreviewedDeliveredSupplierOrder => _pick(
      'Choose an unreviewed delivered supplier order.',
      'ऐसा डिलीवर हुआ सप्लायर ऑर्डर चुनें जिसकी राय बाकी है।',
      'Aisa deliver hua supplier order chunein jiski raay baaki hai.');
  String get chooseMaterialsAndExplainIssueInAt => _pick(
      'Choose materials and explain the issue in at least 12 characters.',
      'मैटेरियल चुनें और समस्या कम से कम 12 अक्षरों में बताएं।',
      'Material chunein aur samasya kam se kam 12 aksharon mein batayein.');
  String get chooseNonOverlappingShopHoursWithClosing => _pick(
      'Choose non-overlapping shop hours with closing after opening.',
      'दुकान का समय ऐसा चुनें जो आपस में न टकराए और बंद होने का समय खुलने के बाद हो।',
      'Dukaan ka samay aisa chunein jo aapas mein na takraye aur band hone ka samay khulne ke baad ho.');
  String get chooseYourDeliveryAddressFirstThenReorder => _pick(
      'Choose your delivery address first, then reorder.',
      'पहले डिलीवरी पता चुनें, फिर दोबारा ऑर्डर करें।',
      'Pehle delivery pata chunein, phir dobara order karein.');
  String get clerkCouldNotConnectCheckYourInternet => _pick(
      'Clerk could not connect. Check your internet connection, then tap Sign in, Create account or Retry connection.',
      'Clerk जुड़ नहीं सका। इंटरनेट जांचें, फिर लॉगिन, अकाउंट बनाएं या फिर जोड़ें दबाएं।',
      'Clerk jud nahi saka. Internet check karein, phir login, account banayein ya phir jodein dabayein.');
  String get clerkReturnedIncompleteAccountSession => _pick(
      'Clerk returned an incomplete account session.',
      'Clerk ने अधूरा अकाउंट सेशन दिया।',
      'Clerk ne adhoora account session diya.');
  String get clerkSessionExpired => _pick('Clerk session expired.',
      'Clerk सेशन खत्म हो गया।', 'Clerk session khatam ho gaya.');
  String get clerkSessionExpiredSignInToContinue => _pick(
      'Clerk session expired. Sign in to continue.',
      'Clerk सेशन खत्म हो गया। आगे बढ़ने के लिए लॉगिन करें।',
      'Clerk session khatam ho gaya. Aage badhne ke liye login karein.');
  String get clerkSignInCouldNotOpenCheck => _pick(
      'Clerk sign-in could not open. Check your internet connection and try again.',
      'Clerk लॉगिन खुल नहीं सका। इंटरनेट जांचें और फिर कोशिश करें।',
      'Clerk login khul nahi saka. Internet check karein aur phir try karein.');
  String get configureTrustedHttpsApiOrigin => _pick(
      'Configure a trusted HTTPS API origin.',
      'भरोसेमंद HTTPS API पता सेट करें।',
      'Bharosemand HTTPS API pata set karein.');
  String get confirm => _pick('Confirm', 'पक्का करें', 'Pakka karein');
  String get confirmAcceptance =>
      _pick('Confirm acceptance', 'स्वीकार पक्का करें', 'Accept pakka karein');
  String get confirmCancel =>
      _pick('Confirm cancel', 'रद्द करना पक्का करें', 'Cancel pakka karein');
  String get confirmDelivery =>
      _pick('Confirm delivery', 'डिलीवरी पक्का करें', 'Delivery pakka karein');
  String get confirmDeliveryWindow => _pick('Confirm delivery window?',
      'डिलीवरी समय पक्का करें?', 'Delivery samay pakka karein?');
  String get confirmReturnedGoods => _pick('Confirm returned goods',
      'वापस आया सामान पक्का करें', 'Wapas aaya samaan pakka karein');
  String get continueLabel => _pick('Continue', 'आगे बढ़ें', 'Aage badhein');
  String get couldNotConfirmSubmissionReturnToApplications => _pick(
      'Could not confirm submission. Return to applications and refresh before retrying.',
      'जमा होने की पुष्टि नहीं हुई। अर्ज़ियों पर वापस जाकर फिर देखें, फिर कोशिश करें।',
      'Jama hone ki pushti nahi hui. Arziyon par wapas jaakar phir dekhein, phir try karein.');
  String get couldNotConfirmOrderDecisionRefreshQueue => _pick(
      'Could not confirm the order decision. Refresh the queue.',
      'ऑर्डर फैसले की पुष्टि नहीं हुई। सूची फिर देखें।',
      'Order faisle ki pushti nahi hui. List phir dekhein.');
  String get couldNotConfirmSavedAddress => _pick(
      'Could not confirm the saved address.',
      'सेव पता पक्का नहीं हो सका।',
      'Save pata pakka nahi ho saka.');
  String get couldNotFindIndianDeliveryAddressSearch => _pick(
      'Could not find an Indian delivery address. Search manually.',
      'भारत का डिलीवरी पता नहीं मिला। खुद खोजें।',
      'Bharat ka delivery pata nahi mila. Khud khojein.');
  String get couldNotLoadAllRecordsPleaseRetry => _pick(
      'Could not load all records. Please retry.',
      'सारे रिकॉर्ड लोड नहीं हुए। फिर कोशिश करें।',
      'Saare record load nahi hue. Phir try karein.');
  String get couldNotLoadAllSitesTryAgain => _pick(
      'Could not load all sites. Try again.',
      'सारी साइट लोड नहीं हुईं। फिर कोशिश करें।',
      'Saari site load nahi huin. Phir try karein.');
  String get couldNotLoadApprovedProductsRetry => _pick(
      'Could not load approved products. Retry.',
      'मंज़ूर प्रोडक्ट लोड नहीं हुए। फिर कोशिश करें।',
      'Manzoor product load nahi hue. Phir try karein.');
  String get couldNotLoadStockTryAgain => _pick(
      'Could not load stock. Try again.',
      'स्टॉक लोड नहीं हुआ। फिर कोशिश करें।',
      'Stock load nahi hua. Phir try karein.');
  String get couldNotLoadSupplierApplicationsPleaseRetry => _pick(
      'Could not load supplier applications. Please retry.',
      'सप्लायर अर्ज़ियां लोड नहीं हुईं। फिर कोशिश करें।',
      'Supplier arziyaan load nahi huin. Phir try karein.');
  String get couldNotLoadYourDeliveryAreasTry => _pick(
      'Could not load your delivery areas. Try again.',
      'आपके डिलीवरी इलाके लोड नहीं हुए। फिर कोशिश करें।',
      'Aapke delivery ilaake load nahi hue. Phir try karein.');
  String get couldNotOpenFilePickerTryAgain => _pick(
      'Could not open the file picker. Try again.',
      'फाइल चुनने वाला खुल नहीं सका। फिर कोशिश करें।',
      'File chunne wala khul nahi saka. Phir try karein.');
  String get couldNotRefreshBusinessDataCheckYour => _pick(
      'Could not refresh business data. Check your connection and retry.',
      'बिज़नेस जानकारी ताज़ा नहीं हुई। कनेक्शन जांचकर फिर कोशिश करें।',
      'Business jaankari taaza nahi hui. Connection check karke phir try karein.');
  String get couldNotRestoreSavedCheckoutSelectionsReview => _pick(
      'Could not restore saved checkout selections. Review your orders and discounts before paying.',
      'सेव चेकआउट चुनाव वापस नहीं आए। पेमेंट से पहले ऑर्डर और छूट जांचें।',
      'Save checkout chunav wapas nahi aaye. Payment se pehle order aur chhoot check karein.');
  String get couldNotSaveOrderRecoveryDetailsCheck => _pick(
      'Could not save order recovery details. Check your device storage and try again.',
      'ऑर्डर रिकवरी जानकारी सेव नहीं हुई। डिवाइस स्टोरेज जांचकर फिर कोशिश करें।',
      'Order recovery jaankari save nahi hui. Device storage check karke phir try karein.');
  String get couldNotUploadThisDocumentPleaseRetry => _pick(
      'Could not upload this document. Please retry or contact support.',
      'यह दस्तावेज़ अपलोड नहीं हुआ। फिर कोशिश करें या सपोर्ट से बात करें।',
      'Ye dastavez upload nahi hua. Phir try karein ya support se baat karein.');
  String get couldNotVerifyAccessYourUnsavedChanges => _pick(
      'Could not verify access. Your unsaved changes are kept here.',
      'एक्सेस जांचा नहीं जा सका। आपके बिना सेव बदलाव यहीं रखे हैं।',
      'Access check nahi ho saka. Aapke bina save badlav yahin rakhe hain.');
  String get couldNotVerifyAvailabilityRevisions => _pick(
      'Could not verify availability revisions.',
      'उपलब्धता बदलाव जांचे नहीं जा सके।',
      'Uplabdhata badlav check nahi ho sake.');
  String get couldNotVerifyInvitationsPreviouslyLoadedRfqs => _pick(
      'Could not verify invitations. Previously loaded RFQs are hidden.',
      'बुलावे जांचे नहीं जा सके। पहले लोड RFQ छिपाए गए हैं।',
      'Bulaave check nahi ho sake. Pehle load RFQ chhupaye gaye hain.');
  String get couldNotVerifyLiveShipmentsStaleData => _pick(
      'Could not verify live shipments. Stale data is hidden.',
      'लाइव शिपमेंट जांचे नहीं जा सके। पुरानी जानकारी छिपाई गई है।',
      'Live shipment check nahi ho sake. Puraani jaankari chhupayi gayi hai.');
  String get couldNotVerifySubmissionResponse => _pick(
      'Could not verify submission response.',
      'जमा जवाब जांचा नहीं जा सका।',
      'Jama jawab check nahi ho saka.');
  String get couldNotVerifySuggestionRetrySameRequest => _pick(
      'Could not verify suggestion. Retry the same request.',
      'सुझाव जांचा नहीं जा सका। वही मांग फिर भेजें।',
      'Sujhav check nahi ho saka. Wahi maang phir bhejein.');
  String get couldNotVerifyConversation => _pick(
      'Could not verify the conversation.',
      'बातचीत जांची नहीं जा सकी।',
      'Batcheet check nahi ho saki.');
  String get couldNotVerifyThisCheckoutPleaseCheck => _pick(
      'Could not verify this checkout. Please check your cart.',
      'यह चेकआउट जांचा नहीं जा सका। अपना कार्ट जांचें।',
      'Ye checkout check nahi ho saka. Apna cart check karein.');
  String get couldNotVerifyThisSupplierPleaseRetry => _pick(
      'Could not verify this supplier. Please retry.',
      'यह सप्लायर जांचा नहीं जा सका। फिर कोशिश करें।',
      'Ye supplier check nahi ho saka. Phir try karein.');
  String get couldNotVerifyYourSupplierAccountPlease => _pick(
      'Could not verify your supplier account. Please retry.',
      'आपका सप्लायर अकाउंट जांचा नहीं जा सका। फिर कोशिश करें।',
      'Aapka supplier account check nahi ho saka. Phir try karein.');
  String get couldnTUpdateYourCartTryAgain => _pick(
      'Couldn’t update your cart. Try again.',
      'कार्ट अपडेट नहीं हुआ। फिर कोशिश करें।',
      'Cart update nahi hua. Phir try karein.');
  String get customerDeliveryOtp => _pick('Customer delivery OTP',
      'ग्राहक का डिलीवरी OTP', 'Customer ka delivery OTP');
  String get customerDeliveryRequests => _pick('Customer delivery requests',
      'ग्राहक डिलीवरी मांगें', 'Customer delivery maangein');
  String get deliveryAddressChangedPleaseCheckAgain => _pick(
      'Delivery address changed. Please check again.',
      'डिलीवरी पता बदल गया। फिर जांचें।',
      'Delivery pata badal gaya. Phir check karein.');
  String get deliveryAddressOrAccountChangedOpenDeals => _pick(
      'Delivery address or account changed. Open deals again.',
      'डिलीवरी पता या अकाउंट बदल गया। डील फिर खोलें।',
      'Delivery pata ya account badal gaya. Deal phir kholein.');
  String get deliveryConfirmationCouldNotBeVerifiedCheck => _pick(
      'Delivery confirmation could not be verified. Check the latest windows.',
      'डिलीवरी पुष्टि जांची नहीं जा सकी। ताज़ा समय देखें।',
      'Delivery pushti check nahi ho saki. Taaza samay dekhein.');
  String get deliverySiteSelected => _pick('Delivery site selected',
      'डिलीवरी साइट चुन ली गई', 'Delivery site chun li gayi');
  String get deliveryUpdateWasNotConfirmedCheckLatest => _pick(
      'Delivery update was not confirmed. Check the latest request before trying again.',
      'डिलीवरी अपडेट पक्का नहीं हुआ। फिर कोशिश से पहले ताज़ा मांग जांचें।',
      'Delivery update pakka nahi hua. Phir try se pehle taaza maang check karein.');
  String get discard => _pick('Discard', 'छोड़ दें', 'Chhod dein');
  String get discardRegistration => _pick('Discard registration?',
      'रजिस्ट्रेशन छोड़ दें?', 'Registration chhod dein?');
  String get documentUploadIsTemporarilyUnavailable => _pick(
      'Document upload is temporarily unavailable.',
      'दस्तावेज़ अपलोड कुछ समय के लिए बंद है।',
      'Dastavez upload kuch samay ke liye band hai.');
  String get done => _pick('Done', 'हो गया', 'Ho gaya');
  String get enterMessage =>
      _pick('Enter a message.', 'संदेश लिखें।', 'Sandesh likhein.');
  String get enterProjectName => _pick(
      'Enter a project name.', 'प्रोजेक्ट नाम लिखें।', 'Project naam likhein.');
  String get enterSiteNameChooseAvailableAddressAnd => _pick(
      'Enter a site name, choose an available address and review its project.',
      'साइट नाम लिखें, उपलब्ध पता चुनें और उसका प्रोजेक्ट जांचें।',
      'Site naam likhein, uplabdh pata chunein aur uska project check karein.');
  String get enterValidQuantityGreaterThanZeroFor => _pick(
      'Enter a valid quantity greater than zero for every selected product, no more than ordered.',
      'हर चुने प्रोडक्ट के लिए शून्य से बड़ी सही मात्रा लिखें, ऑर्डर से ज़्यादा नहीं।',
      'Har chune product ke liye shunya se badi sahi matra likhein, order se zyada nahi.');
  String get enterVehicleClassExactAmountsAndPositive => _pick(
      'Enter a vehicle class, exact amounts and positive capacities.',
      'वाहन प्रकार, सही रकम और सकारात्मक क्षमता लिखें।',
      'Vaahan prakar, sahi rakam aur sakaratmak kshamata likhein.');
  String get enterCumulativeQuantitiesActuallyReceivedIncludingZero => _pick(
      'Enter cumulative quantities actually received, including zero for missing goods, and their condition. This never issues a refund or restocks materials.',
      'असल में मिली कुल मात्रा लिखें, गायब सामान के लिए शून्य समेत, और उनकी हालत। इससे कभी रिफंड नहीं मिलता और मैटेरियल स्टॉक में वापस नहीं जाता।',
      'Asal mein mili kul matra likhein, gayab samaan ke liye shunya samet, aur unki haalat. Isse kabhi refund nahi milta aur material stock mein wapas nahi jata.');
  String get enterProductYouHaveInYourWarehouse => _pick(
      'Enter the product you have in your warehouse.',
      'वह प्रोडक्ट लिखें जो आपके गोदाम में है।',
      'Wah product likhein jo aapke godam mein hai.');
  String get enterQuantityActuallyAcceptedForEachMaterial => _pick(
      'Enter the quantity actually accepted for each material. If all quantities are zero, this records a failed handover and opens a support review, not a delivery.',
      'हर मैटेरियल की असली स्वीकार मात्रा लिखें। अगर सब मात्रा शून्य है, तो यह फेल हैंडओवर दर्ज होगा और सपोर्ट जांच खुलेगी, डिलीवरी नहीं।',
      'Har material ki asli accept matra likhein. Agar sab matra shunya hai, to ye fail handover darj hoga aur support jaanch khulegi, delivery nahi.');
  String get enterValidExactUnitPricesGstPercentages => _pick(
      'Enter valid, exact unit prices, GST percentages and freight.',
      'सही यूनिट कीमत, GST प्रतिशत और भाड़ा लिखें।',
      'Sahi unit keemat, GST pratishat aur bhada likhein.');
  String get existingApprovedPromisesStayInEffectUntil => _pick(
      'Existing approved promises stay in effect until a new revision is approved.',
      'मौजूदा मंज़ूर वादे तब तक लागू रहेंगे जब तक नया बदलाव मंज़ूर न हो।',
      'Maujuda manzoor vaade tab tak laagu rahenge jab tak naya badlav manzoor na ho.');
  String get financeRecordsCouldNotBeVerifiedOld => _pick(
      'Finance records could not be verified. Old data is hidden.',
      'फाइनेंस रिकॉर्ड जांचे नहीं जा सके। पुरानी जानकारी छिपाई गई है।',
      'Finance record check nahi ho sake. Puraani jaankari chhupayi gayi hai.');
  String get goodsPhysicallyReceived => _pick('Goods physically received',
      'सामान असल में मिल गया', 'Samaan asal mein mil gaya');
  String get invalidRequest =>
      _pick('Invalid request.', 'गलत मांग।', 'Galat maang.');
  String get issueGstDocument => _pick('Issue GST document?',
      'GST दस्तावेज़ जारी करें?', 'GST dastavez jaari karein?');
  String get issueFullReturnGstCreditNote => _pick(
      'Issue full-return GST credit note?',
      'पूरी वापसी का GST क्रेडिट नोट जारी करें?',
      'Poori wapsi ka GST credit note jaari karein?');
  String get issueServerCalculatedDocument => _pick(
      'Issue server-calculated document',
      'सर्वर हिसाब वाला दस्तावेज़ जारी करें',
      'Server hisaab wala dastavez jaari karein');
  String get keepEditing =>
      _pick('Keep editing', 'बदलाव जारी रखें', 'Badlav jaari rakhein');
  String get keepRejectedGoodsSeparateFromSellableStock => _pick(
      'Keep rejected goods separate from sellable stock. Await explicit Support disposition.',
      'रिजेक्ट सामान बिकने वाले स्टॉक से अलग रखें। सपोर्ट के साफ फैसले का इंतज़ार करें।',
      'Reject samaan bikne wale stock se alag rakhein. Support ke saaf faisle ka intezaar karein.');
  String get leave => _pick('Leave', 'छोड़कर जाएं', 'Chhodkar jayein');
  String get leaveUnconfirmedSubmission => _pick(
      'Leave unconfirmed submission?',
      'बिना पुष्टि जमा छोड़ दें?',
      'Bina pushti jama chhod dein?');
  String get listingSavedCheckItsApprovalStatus => _pick(
      'Listing saved. Check its approval status.',
      'लिस्टिंग सेव हो गई। इसकी मंज़ूरी स्थिति जांचें।',
      'Listing save ho gayi. Iski manzoori sthiti check karein.');
  String get locationPermissionIsUnavailableYouCanSearch => _pick(
      'Location permission is unavailable. You can search manually.',
      'लोकेशन अनुमति नहीं मिली। आप खुद खोज सकते हैं।',
      'Location anumati nahi mili. Aap khud khoj sakte hain.');
  String get materialDetailsCouldNotBeVerified => _pick(
      'Material details could not be verified.',
      'मैटेरियल जानकारी जांची नहीं जा सकी।',
      'Material jaankari check nahi ho saki.');
  String get minimumOrderAmount => _pick(
      'Minimum order amount', 'न्यूनतम ऑर्डर रकम', 'Nayuntam order rakam');
  String get networkOutcomeIsUncertainRefreshCoverageBefore => _pick(
      'Network outcome is uncertain. Refresh coverage before retrying.',
      'नेटवर्क परिणाम पक्का नहीं है। फिर कोशिश से पहले कवरेज फिर देखें।',
      'Network parinaam pakka nahi hai. Phir try se pehle coverage phir dekhein.');
  String get newWarehouse => _pick('New warehouse', 'नया गोदाम', 'Naya godam');
  String get noActivePaymentWindowWasFoundRefresh => _pick(
      'No active payment window was found. Refresh this order for its latest status.',
      'कोई चालू पेमेंट विंडो नहीं मिली। ताज़ा स्थिति के लिए यह ऑर्डर फिर देखें।',
      'Koi chalu payment window nahi mili. Taaza sthiti ke liye ye order phir dekhein.');
  String get noActiveWarehouseFoundPleaseActivateWarehouse => _pick(
      'No active warehouse found. Please activate a warehouse in the Stock tab first.',
      'कोई चालू गोदाम नहीं मिला। पहले स्टॉक टैब में गोदाम चालू करें।',
      'Koi chalu godam nahi mila. Pehle Stock tab mein godam chalu karein.');
  String get noOrderWasPlacedReviewNewPrice => _pick(
      'No order was placed. Review a new price and delivery confirmation.',
      'कोई ऑर्डर नहीं दिया गया। नई कीमत और डिलीवरी पुष्टि जांचें।',
      'Koi order nahi diya gaya. Nayi keemat aur delivery pushti check karein.');
  String get noSupplierOffersAreAvailableToInvite => _pick(
      'No supplier offers are available to invite for this material yet.',
      'इस मैटेरियल के लिए बुलाने को अभी कोई सप्लायर ऑफर नहीं है।',
      'Is material ke liye bulane ko abhi koi supplier offer nahi hai.');
  String get oneOrMoreDetailsAreInvalidReview => _pick(
      'One or more details are invalid. Review all steps.',
      'एक या ज़्यादा जानकारी गलत है। सारे कदम जांचें।',
      'Ek ya zyada jaankari galat hai. Saare kadam check karein.');
  String get onlySplyzoCanConfirmNextShipmentStatus => _pick(
      'Only Splyzo can confirm the next shipment status. ',
      'अगली शिपमेंट स्थिति सिर्फ Splyzo पक्का कर सकता है।',
      'Agli shipment sthiti sirf Splyzo pakka kar sakta hai.');
  String get onlyCompletePhysicallyReceivedReturnQualifiesAnd => _pick(
      'Only a complete physically received return qualifies, and the issuer must be independent of its goods receiver. Splyzo validates this and calculates all tax. Issuing a credit note is not a refund.',
      'सिर्फ पूरी असल मिली वापसी मान्य है, और जारी करने वाला सामान लेने वाले से अलग होना चाहिए। Splyzo यह जांचता है और सारा टैक्स निकालता है। क्रेडिट नोट जारी करना रिफंड नहीं है।',
      'Sirf poori asal mili wapsi maanya hai, aur jaari karne wala samaan lene wale se alag hona chahiye. Splyzo ye check karta hai aur saara tax nikalta hai. Credit note jaari karna refund nahi hai.');
  String get openAndroidAppToUseSecureCheckout => _pick(
      'Open the Android app to use secure checkout.',
      'सुरक्षित चेकआउट के लिए Android ऐप खोलें।',
      'Surakshit checkout ke liye Android app kholein.');
  String get orderNotConfirmedCheckAgain => _pick(
      'Order not confirmed. Check again.',
      'ऑर्डर पक्का नहीं हुआ। फिर जांचें।',
      'Order pakka nahi hua. Phir check karein.');
  String get orderNotConfirmedCheckYourOrdersBefore => _pick(
      'Order not confirmed. Check your orders before trying again.',
      'ऑर्डर पक्का नहीं हुआ। फिर कोशिश से पहले अपने ऑर्डर जांचें।',
      'Order pakka nahi hua. Phir try se pehle apne order check karein.');
  String get orderQueueUnavailablePreviousOrderDetailsWere => _pick(
      'Order queue unavailable. Previous order details were cleared.',
      'ऑर्डर सूची उपलब्ध नहीं है। पिछली ऑर्डर जानकारी साफ कर दी गई।',
      'Order list uplabdh nahi hai. Pichhli order jaankari saaf kar di gayi.');
  String get orderRecordsCouldNotBeReadTry => _pick(
      'Order records could not be read. Try again.',
      'ऑर्डर रिकॉर्ड पढ़े नहीं जा सके। फिर कोशिश करें।',
      'Order record padhe nahi ja sake. Phir try karein.');
  String get orderRecoveryDetailsCouldNotBeVerified => _pick(
      'Order recovery details could not be verified. Check the latest price.',
      'ऑर्डर रिकवरी जानकारी जांची नहीं जा सकी। ताज़ा कीमत देखें।',
      'Order recovery jaankari check nahi ho saki. Taaza keemat dekhein.');
  String get orderReference =>
      _pick('Order reference', 'ऑर्डर संदर्भ', 'Order sandarbh');
  String get outcomeUncertainCloseAndRefreshBeforeAny => _pick(
      'Outcome uncertain. Close and refresh before any retry.',
      'परिणाम पक्का नहीं है। कोई फिर कोशिश से पहले बंद करके फिर देखें।',
      'Parinaam pakka nahi hai. Koi phir try se pehle band karke phir dekhein.');
  String get outcomeUncertainCloseAndRefreshNeverSubmit => _pick(
      'Outcome uncertain. Close and refresh; never submit a new receipt intent.',
      'परिणाम पक्का नहीं है। बंद करके फिर देखें; नई रसीद मांग कभी जमा न करें।',
      'Parinaam pakka nahi hai. Band karke phir dekhein; nayi raseed maang kabhi jama na karein.');
  String get outcomeUncertainRefreshShipmentsBeforeTryingAgain => _pick(
      'Outcome uncertain. Refresh shipments before trying again.',
      'परिणाम पक्का नहीं है। फिर कोशिश से पहले शिपमेंट फिर देखें।',
      'Parinaam pakka nahi hai. Phir try se pehle shipment phir dekhein.');
  String get outcomeUncertainRefreshWarehousesBeforeTryingAgain => _pick(
      'Outcome uncertain. Refresh warehouses before trying again.',
      'परिणाम पक्का नहीं है। फिर कोशिश से पहले गोदाम फिर देखें।',
      'Parinaam pakka nahi hai. Phir try se pehle godam phir dekhein.');
  String get outcomeUnknownRefreshBeforeTryingAgainDo => _pick(
      'Outcome unknown. Refresh before trying again; do not duplicate an invoice or receipt.',
      'परिणाम पता नहीं है। फिर कोशिश से पहले पेज फिर देखें; इनवॉइस या रसीद दोबारा न बनाएं।',
      'Parinaam pata nahi hai. Phir try se pehle page refresh karein; invoice ya raseed dobara na banayein.');
  String get outcomeUnknownRefreshOrdersBeforeAttemptingAnother => _pick(
      'Outcome unknown. Refresh orders before attempting another action.',
      'परिणाम पता नहीं है। दूसरा काम करने से पहले ऑर्डर फिर देखें।',
      'Parinaam pata nahi hai. Doosra kaam karne se pehle order phir dekhein.');
  String get paymentIsBeingVerifiedRefreshThisOrder => _pick(
      'Payment is being verified. Refresh this order before starting another payment.',
      'पेमेंट जांचा जा रहा है। दूसरा पेमेंट शुरू करने से पहले यह ऑर्डर फिर देखें।',
      'Payment check ho raha hai. Doosra payment shuru karne se pehle ye order phir dekhein.');
  String get paymentNotConfirmedYetCheckStatusBefore => _pick(
      'Payment not confirmed yet. Check status before trying again.',
      'पेमेंट अभी पक्का नहीं हुआ। फिर कोशिश से पहले स्थिति जांचें।',
      'Payment abhi pakka nahi hua. Phir try se pehle sthiti check karein.');
  String get paymentNotConfirmedYetCheckYourOrder => _pick(
      'Payment not confirmed yet. Check your order status before trying again.',
      'पेमेंट अभी पक्का नहीं हुआ। फिर कोशिश से पहले ऑर्डर स्थिति जांचें।',
      'Payment abhi pakka nahi hua. Phir try se pehle order sthiti check karein.');
  String get paymentStatusIsUnclearContactSupportBefore => _pick(
      'Payment status is unclear. Contact support before paying again.',
      'पेमेंट स्थिति साफ नहीं है। फिर पेमेंट से पहले सपोर्ट से बात करें।',
      'Payment sthiti saaf nahi hai. Phir payment se pehle support se baat karein.');
  String get physicalReceiptNotConfirmedRefreshBeforeTrying => _pick(
      'Physical receipt not confirmed. Refresh before trying again.',
      'असली प्राप्ति पक्का नहीं हुई। फिर कोशिश से पहले पेज फिर देखें।',
      'Asli prapti pakka nahi hui. Phir try se pehle page refresh karein.');
  String get pleaseAddSubjectAndMessageOfAt => _pick(
      'Please add a subject and message of at least 8 characters each.',
      'विषय और संदेश दोनों कम से कम 8 अक्षरों के लिखें।',
      'Vishay aur sandesh dono kam se kam 8 aksharon ke likhein.');
  String get pleaseCheckDetailsAndTryAgain => _pick(
      'Please check the details and try again.',
      'जानकारी जांचें और फिर कोशिश करें।',
      'Jaankari check karein aur phir try karein.');
  String get pricingOutcomeIsUncertainCloseAndRefresh => _pick(
      'Pricing outcome is uncertain. Close and refresh before another change.',
      'कीमत परिणाम पक्का नहीं है। दूसरा बदलाव करने से पहले बंद करके फिर देखें।',
      'Keemat parinaam pakka nahi hai. Doosra badlav karne se pehle band karke phir dekhein.');
  String get pricingWasNotConfirmedReviewTierRules => _pick(
      'Pricing was not confirmed. Review the tier rules.',
      'कीमत पक्का नहीं हुई। स्तर नियम जांचें।',
      'Keemat pakka nahi hui. Star niyam check karein.');
  String get privatePreviewUnavailable => _pick('Private preview unavailable.',
      'प्राइवेट झलक उपलब्ध नहीं है।', 'Private jhalak uplabdh nahi hai.');
  String get productSuggestionsAreNotAvailableOnThis => _pick(
      'Product suggestions are not available on this server yet.',
      'प्रोडक्ट सुझाव इस सर्वर पर अभी उपलब्ध नहीं हैं।',
      'Product sujhav is server par abhi uplabdh nahi hain.');
  String get quantityMustBePositive => _pick('Quantity must be positive.',
      'मात्रा शून्य से बड़ी होनी चाहिए।', 'Matra shunya se badi honi chahiye.');
  String get quoteWasNotConfirmedCheckValuesOr => _pick(
      'Quote was not confirmed. Check values or contact support.',
      'रेट पक्का नहीं हुआ। कीमत जांचें या सपोर्ट से बात करें।',
      'Rate pakka nahi hua. Keemat check karein ya support se baat karein.');
  String get receiptOutcomeIsUncertainRefreshBeforeAttempting => _pick(
      'Receipt outcome is uncertain. Refresh before attempting again.',
      'रसीद परिणाम पक्का नहीं है। फिर कोशिश से पहले पेज फिर देखें।',
      'Raseed parinaam pakka nahi hai. Phir try se pehle page refresh karein.');
  String get recordCashFromDelivery => _pick('Record cash from delivery',
      'डिलीवरी से कैश दर्ज करें', 'Delivery se cash darj karein');
  String get reopenThisQuotation => _pick(
      'Reopen this quotation?', 'यह रेट फिर खोलें?', 'Ye rate phir kholein?');
  String get requestStockedRevision => _pick('Request a stocked revision?',
      'स्टॉक वाला बदलाव मांगें?', 'Stock wala badlav maangein?');
  String get returnQuantityMustBePositive => _pick(
      'Return quantity must be positive.',
      'वापसी मात्रा शून्य से बड़ी होनी चाहिए।',
      'Wapsi matra shunya se badi honi chahiye.');
  String get returnTerms =>
      _pick('Return terms', 'वापसी शर्तें', 'Wapsi shartein');
  String get reviewSubmittedForModeration => _pick(
      'Review submitted for moderation.',
      'राय जांच के लिए जमा हो गई।',
      'Raay jaanch ke liye jama ho gayi.');
  String get reviewSelectedClosureDates => _pick(
      'Review the selected closure dates.',
      'चुनी बंद तारीखें जांचें।',
      'Chuni band tareekhein check karein.');
  String get reviewedRejectedQuantitiesRemainUndeliveredContactSupport => _pick(
      'Reviewed: rejected quantities remain undelivered. Contact Support for separate financial review.',
      'जांच हो गई: रिजेक्ट मात्रा डिलीवर नहीं हुई। अलग पैसे जांच के लिए सपोर्ट से बात करें।',
      'Jaanch ho gayi: reject matra deliver nahi hui. Alag paise jaanch ke liye support se baat karein.');
  String get revisionSubmittedForApproval => _pick(
      'Revision submitted for approval.',
      'बदलाव मंज़ूरी के लिए जमा हो गया।',
      'Badlav manzoori ke liye jama ho gaya.');
  String get saveMinimum =>
      _pick('Save minimum', 'न्यूनतम सेव करें', 'Nayuntam save karein');
  String get saveStockEntry => _pick(
      'Save stock entry', 'स्टॉक एंट्री सेव करें', 'Stock entry save karein');
  String get savedCheckoutCouldNotBeVerifiedAnd => _pick(
      'Saved checkout could not be verified and was cleared. No order was placed with incomplete details. Review a new price.',
      'सेव चेकआउट जांचा नहीं जा सका और साफ कर दिया गया। अधूरी जानकारी से कोई ऑर्डर नहीं दिया गया। नई कीमत जांचें।',
      'Save checkout check nahi ho saka aur saaf kar diya gaya. Adhoori jaankari se koi order nahi diya gaya. Nayi keemat check karein.');
  String get savedShoppingSelectionsCouldNotBeStored => _pick(
      'Saved shopping selections could not be stored. Review discounts before paying.',
      'सेव खरीद चुनाव रखे नहीं जा सके। पेमेंट से पहले छूट जांचें।',
      'Save khareed chunav rakhe nahi ja sake. Payment se pehle chhoot check karein.');
  String get savedToYourWishlist => _pick('Saved to your wishlist',
      'आपकी पसंद सूची में सेव हो गया', 'Aapki pasand list mein save ho gaya');
  String get secureAccountRequired => _pick('Secure account required',
      'सुरक्षित अकाउंट चाहिए', 'Surakshit account chahiye');
  String get secureAccountVerificationIsUnavailablePleaseRetry => _pick(
      'Secure account verification is unavailable. Please retry.',
      'सुरक्षित अकाउंट जांच उपलब्ध नहीं है। फिर कोशिश करें।',
      'Surakshit account jaanch uplabdh nahi hai. Phir try karein.');
  String get secureSignInIsNotConfiguredFor => _pick(
      'Secure sign-in is not configured for this build.',
      'इस बिल्ड के लिए सुरक्षित लॉगिन सेट नहीं है।',
      'Is build ke liye surakshit login set nahi hai.');
  String get shipmentActionNotConfirmedRefreshBeforeTrying => _pick(
      'Shipment action not confirmed. Refresh before trying again.',
      'शिपमेंट काम पक्का नहीं हुआ। फिर कोशिश से पहले पेज फिर देखें।',
      'Shipment kaam pakka nahi hua. Phir try se pehle page refresh karein.');
  String get shipmentStateOrStockAllocationChangedRefresh => _pick(
      'Shipment state or stock allocation changed. Refresh before a new action.',
      'शिपमेंट स्थिति या रखा स्टॉक बदल गया। नए काम से पहले पेज फिर देखें।',
      'Shipment sthiti ya rakha stock badal gaya. Naye kaam se pehle page refresh karein.');
  String get signInToContinue => _pick('Sign in to continue.',
      'आगे बढ़ने के लिए लॉगिन करें।', 'Aage badhne ke liye login karein.');
  String get signInToSaveYourDeliveryAddress => _pick(
      'Sign in to save your delivery address.',
      'डिलीवरी पता सेव करने के लिए लॉगिन करें।',
      'Delivery pata save karne ke liye login karein.');
  String get signOut70d4 =>
      _pick('Sign out?', 'लॉग आउट करें?', 'Log out karein?');
  String get signInCouldNotConnectPleaseRetry => _pick(
      'Sign-in could not connect. Please retry.',
      'लॉगिन जुड़ नहीं सका। फिर कोशिश करें।',
      'Login jud nahi saka. Phir try karein.');
  String get signInCouldNotConnectYouCan => _pick(
      'Sign-in could not connect. You can still browse materials.',
      'लॉगिन जुड़ नहीं सका। आप फिर भी मैटेरियल देख सकते हैं।',
      'Login jud nahi saka. Aap phir bhi material dekh sakte hain.');
  String get signInWasCancelled => _pick(
      'Sign-in was cancelled.', 'लॉगिन रद्द हो गया।', 'Login cancel ho gaya.');
  String get signOutCouldNotCompletePleaseRetry => _pick(
      'Sign-out could not complete. Please retry.',
      'लॉग आउट पूरा नहीं हुआ। फिर कोशिश करें।',
      'Log out poora nahi hua. Phir try karein.');
  String get signedOutLocallyRemoteRevocationWasNot => _pick(
      'Signed out locally; remote revocation was not confirmed.',
      'इस डिवाइस से लॉग आउट हो गया; दूर से रद्द होने की पुष्टि नहीं हुई।',
      'Is device se log out ho gaya; door se cancel hone ki pushti nahi hui.');
  String get signedOutOnThisDeviceButRemote => _pick(
      'Signed out on this device, but remote revocation could not complete. Please retry when online.',
      'इस डिवाइस से लॉग आउट हो गया, लेकिन दूर से रद्द करना पूरा नहीं हुआ। ऑनलाइन होने पर फिर कोशिश करें।',
      'Is device se log out ho gaya, lekin door se cancel karna poora nahi hua. Online hone par phir try karein.');
  String get splyzoCreatesInvoiceNumberGstTaxableAmounts => _pick(
      'Splyzo creates the invoice number, GST, taxable amounts and snapshots from the authoritative order. You cannot supply prices or tax. This is a statutory record.',
      'Splyzo असली ऑर्डर से इनवॉइस नंबर, GST, टैक्स वाली रकम और स्नैपशॉट बनाता है। आप कीमत या टैक्स नहीं दे सकते। यह कानूनी रिकॉर्ड है।',
      'Splyzo asli order se invoice number, GST, tax wali rakam aur snapshot banata hai. Aap keemat ya tax nahi de sakte. Ye kanooni record hai.');
  String get splyzoIsNotConfiguredForThisBuild => _pick(
      'Splyzo is not configured for this build.',
      'इस बिल्ड के लिए Splyzo सेट नहीं है।',
      'Is build ke liye Splyzo set nahi hai.');
  String get splyzoWillCheckPaymentOrCashOn => _pick(
      'Splyzo will check payment or cash-on-delivery eligibility and reserved stock before confirming this order.',
      'Splyzo इस ऑर्डर को पक्का करने से पहले पेमेंट या कैश-ऑन-डिलीवरी योग्यता और रखा स्टॉक जांचेगा।',
      'Splyzo is order ko pakka karne se pehle payment ya cash-on-delivery yogyata aur rakha stock check karega.');
  String get stay => _pick('Stay', 'रुकें', 'Rukein');
  String get stayHere => _pick('Stay here', 'यहीं रुकें', 'Yahin rukein');
  String get staySignedIn =>
      _pick('Stay signed in', 'लॉगिन रहें', 'Login rahein');
  String get stockEntrySaved => _pick('Stock entry saved.',
      'स्टॉक एंट्री सेव हो गई।', 'Stock entry save ho gayi.');
  String get stockRemainsManagedInInventoryOpeningHours => _pick(
      'Stock remains managed in Inventory. Opening hours and delivery estimates require admin approval. All dates and times are IST.',
      'स्टॉक इन्वेंटरी में ही संभलता है। खुलने का समय और डिलीवरी अंदाज़ के लिए एडमिन मंज़ूरी चाहिए। सारी तारीख और समय IST हैं।',
      'Stock inventory mein hi sambhalta hai. Khulne ka samay aur delivery andaz ke liye admin manzoori chahiye. Saari tareekh aur samay IST hain.');
  String get submissionMayHaveCommittedCloseAndRefresh => _pick(
      'Submission may have committed. Close and refresh quote history before trying again.',
      'जमा शायद हो गया है। फिर कोशिश से पहले बंद करके रेट इतिहास फिर देखें।',
      'Jama shayad ho gaya hai. Phir try se pehle band karke rate itihaas phir dekhein.');
  String get submissionOutcomeIsUncertainCloseAndRefresh => _pick(
      'Submission outcome is uncertain. Close and refresh to check status.',
      'जमा परिणाम पक्का नहीं है। स्थिति जांचने के लिए बंद करके फिर देखें।',
      'Jama parinaam pakka nahi hai. Sthiti check karne ke liye band karke phir dekhein.');
  String get submit => _pick('Submit', 'जमा करें', 'Jama karein');
  String get submitForApproval => _pick('Submit for approval',
      'मंज़ूरी के लिए जमा करें', 'Manzoori ke liye jama karein');
  String get submitRevisionForReview => _pick('Submit revision for review?',
      'बदलाव जांच के लिए जमा करें?', 'Badlav jaanch ke liye jama karein?');
  String get submitThisListingForReview => _pick(
      'Submit this listing for review?',
      'यह लिस्टिंग जांच के लिए जमा करें?',
      'Ye listing jaanch ke liye jama karein?');
  String get supplierRfqAccessWasChangedOrRevoked => _pick(
      'Supplier RFQ access was changed or revoked.',
      'सप्लायर RFQ एक्सेस बदल गया या वापस ले लिया गया।',
      'Supplier RFQ access badal gaya ya wapas le liya gaya.');
  String get supplierAccessChangedRecheckCurrentPermissions => _pick(
      'Supplier access changed. Recheck current permissions.',
      'सप्लायर एक्सेस बदल गया। मौजूदा अनुमति फिर जांचें।',
      'Supplier access badal gaya. Maujuda anumati phir check karein.');
  String get supplierAccessIsNotVerifiedDoNot => _pick(
      'Supplier access is not verified. Do not submit again.',
      'सप्लायर एक्सेस जांचा नहीं गया है। फिर जमा न करें।',
      'Supplier access check nahi hua hai. Phir jama na karein.');
  String get supplierAccessWasRevokedOrThisOrder => _pick(
      'Supplier access was revoked or this order is unavailable.',
      'सप्लायर एक्सेस वापस ले लिया गया या यह ऑर्डर उपलब्ध नहीं है।',
      'Supplier access wapas le liya gaya ya ye order uplabdh nahi hai.');
  String get supplierFinancePermissionOrBusinessAccessChanged => _pick(
      'Supplier finance permission or business access changed.',
      'सप्लायर फाइनेंस अनुमति या बिज़नेस एक्सेस बदल गया।',
      'Supplier finance anumati ya business access badal gaya.');
  String get supplierMembershipOrThisOrderIsNo => _pick(
      'Supplier membership or this order is no longer authorized.',
      'सप्लायर सदस्यता या यह ऑर्डर अब अधिकृत नहीं है।',
      'Supplier sadasyata ya ye order ab adhikrit nahi hai.');
  String get supplierPermissionChangedRecheckAccessBeforeActing => _pick(
      'Supplier permission changed. Recheck access before acting.',
      'सप्लायर अनुमति बदल गई। काम से पहले एक्सेस फिर जांचें।',
      'Supplier anumati badal gayi. Kaam se pehle access phir check karein.');
  String get supplierPermissionChangedRecheckAccessBeforeContinuing => _pick(
      'Supplier permission changed. Recheck access before continuing.',
      'सप्लायर अनुमति बदल गई। आगे बढ़ने से पहले एक्सेस फिर जांचें।',
      'Supplier anumati badal gayi. Aage badhne se pehle access phir check karein.');
  String get supplierPermissionChangedRecheckYourActiveMembership => _pick(
      'Supplier permission changed. Recheck your active membership.',
      'सप्लायर अनुमति बदल गई। चालू सदस्यता फिर जांचें।',
      'Supplier anumati badal gayi. Chalu sadasyata phir check karein.');
  String get supplierPermissionChangedRecheckYourRole => _pick(
      'Supplier permission changed. Recheck your role.',
      'सप्लायर अनुमति बदल गई। अपनी भूमिका फिर जांचें।',
      'Supplier anumati badal gayi. Apni bhoomika phir check karein.');
  String get supplierPermissionWasChangedRecheckAccess => _pick(
      'Supplier permission was changed. Recheck access.',
      'सप्लायर अनुमति बदल गई। एक्सेस फिर जांचें।',
      'Supplier anumati badal gayi. Access phir check karein.');
  String get supplierPermissionsChangedCloseAndRecheckAccess => _pick(
      'Supplier permissions changed. Close and recheck access.',
      'सप्लायर अनुमति बदल गई। बंद करके एक्सेस फिर जांचें।',
      'Supplier anumati badal gayi. Band karke access phir check karein.');
  String get supplierPermissionsChangedRecheckYourMembership => _pick(
      'Supplier permissions changed. Recheck your membership.',
      'सप्लायर अनुमति बदल गई। अपनी सदस्यता फिर जांचें।',
      'Supplier anumati badal gayi. Apni sadasyata phir check karein.');
  String get supplierPermissionsChangedRefreshYourAccount => _pick(
      'Supplier permissions changed. Refresh your account.',
      'सप्लायर अनुमति बदल गई। अकाउंट फिर देखें।',
      'Supplier anumati badal gayi. Account phir dekhein.');
  String get splyzoDashboardServiceIsTemporarilyUnavailable => _pick(
      'The Splyzo dashboard service is temporarily unavailable.',
      'Splyzo डैशबोर्ड सेवा कुछ समय के लिए बंद है।',
      'Splyzo dashboard seva kuch samay ke liye band hai.');
  String get applicationResponseCouldNotBeVerifiedNo => _pick(
      'The application response could not be verified. No approval or access is assumed.',
      'अर्ज़ी जवाब जांचा नहीं जा सका। कोई मंज़ूरी या एक्सेस माना नहीं गया है।',
      'Arzi jawab check nahi ho saka. Koi manzoori ya access mana nahi gaya hai.');
  String get backendRejectedThisHandoverOrQuantityCheck => _pick(
      'The backend rejected this handover or quantity. Check the details.',
      'सर्वर ने यह हैंडओवर या मात्रा नहीं मानी। जानकारी जांचें।',
      'Server ne ye handover ya matra nahi mani. Jaankari check karein.');
  String get backendReturnedInvalidSupplierAccessRecord => _pick(
      'The backend returned an invalid supplier access record.',
      'सर्वर ने गलत सप्लायर एक्सेस रिकॉर्ड दिया।',
      'Server ne galat supplier access record diya.');
  String get catalogAdministratorMustApproveThisListingBefore => _pick(
      'The catalog administrator must approve this listing before it becomes public.',
      'यह लिस्टिंग सबको दिखने से पहले कैटलॉग एडमिन को मंज़ूर करनी होगी।',
      'Ye listing sabko dikhne se pehle catalog admin ko manzoor karni hogi.');
  String get connectionIsTakingTooLongPleaseRetry => _pick(
      'The connection is taking too long. Please retry.',
      'कनेक्शन में बहुत समय लग रहा है। फिर कोशिश करें।',
      'Connection mein bahut samay lag raha hai. Phir try karein.');
  String get customerMustRequestNewPriceQuoteAnd => _pick(
      'The customer must request a new price quote and confirm delivery again.',
      'ग्राहक को नया रेट मांगना होगा और डिलीवरी फिर पक्का करनी होगी।',
      'Customer ko naya rate maangna hoga aur delivery phir pakka karni hogi.');
  String get galleryIsFullRemoveSelectedPhotoOr => _pick(
      'The gallery is full. Remove the selected photo or refresh the gallery capacity.',
      'गैलरी भर गई है। चुनी फोटो हटाएं या गैलरी क्षमता फिर देखें।',
      'Gallery bhar gayi hai. Chuni photo hatayein ya gallery kshamata phir dekhein.');
  String get listingChangedCloseAndRefreshBeforeEditing => _pick(
      'The listing changed. Close and refresh before editing again.',
      'लिस्टिंग बदल गई। फिर बदलने से पहले बंद करके फिर देखें।',
      'Listing badal gayi. Phir badalne se pehle band karke phir dekhein.');
  String get publishedPolicyCouldNotBeReadPlease => _pick(
      'The published policy could not be read. Please try again.',
      'छपी नीति पढ़ी नहीं जा सकी। फिर कोशिश करें।',
      'Chhapi neeti padhi nahi ja saki. Phir try karein.');
  String get requestMayHaveReachedServerRefreshTo => _pick(
      'The request may have reached the server. Refresh to check the result before retrying.',
      'मांग सर्वर तक पहुंच गई होगी। फिर कोशिश से पहले परिणाम जांचने के लिए पेज फिर देखें।',
      'Maang server tak pahunch gayi hogi. Phir try se pehle parinaam check karne ke liye page refresh karein.');
  String get revisionMayAlreadyExistYourSavedRequest => _pick(
      'The revision may already exist. Your saved request can be reopened and retried safely on this device.',
      'बदलाव पहले से मौजूद होगा। आपकी सेव मांग इस डिवाइस पर सुरक्षित फिर खोली और कोशिश की जा सकती है।',
      'Badlav pehle se maujood hoga. Aapki save maang is device par surakshit phir kholi aur try ki ja sakti hai.');
  String get serverRejectedDuplicateOrConflictingActionRefresh => _pick(
      'The server rejected a duplicate or conflicting action. Refresh and review before retrying.',
      'सर्वर ने दोहरा या टकराता काम नहीं माना। फिर कोशिश से पहले पेज फिर देखें और जांचें।',
      'Server ne dohra ya takrata kaam nahi mana. Phir try se pehle page refresh karein aur check karein.');
  String get serviceIsTemporarilyUnavailablePleaseRetry => _pick(
      'The service is temporarily unavailable. Please retry.',
      'सेवा कुछ समय के लिए बंद है। फिर कोशिश करें।',
      'Seva kuch samay ke liye band hai. Phir try karein.');
  String get serviceReturnedUnreadableResponsePleaseRetry => _pick(
      'The service returned an unreadable response. Please retry.',
      'सेवा ने न पढ़ा जाने वाला जवाब दिया। फिर कोशिश करें।',
      'Seva ne na padha jane wala jawab diya. Phir try karein.');
  String get supplierMustLinkApprovedStockedOffersThis => _pick(
      'The supplier must link approved stocked offers. This does not accept the quotation or create an order.',
      'सप्लायर को मंज़ूर स्टॉक ऑफर जोड़ने होंगे। इससे रेट स्वीकार नहीं होता और ऑर्डर नहीं बनता।',
      'Supplier ko manzoor stock offer jodne honge. Isse rate accept nahi hota aur order nahi banta.');
  String get thisRfqOrQuotationWasRevisedRefresh => _pick(
      'This RFQ or quotation was revised. Refresh the invitation.',
      'यह RFQ या रेट बदल गया। बुलावा फिर देखें।',
      'Ye RFQ ya rate badal gaya. Bulaava phir dekhein.');
  String get thisAccountDoesNotCurrentlyHaveAccess => _pick(
      'This account does not currently have access to that supplier.',
      'इस अकाउंट को अभी उस सप्लायर का एक्सेस नहीं है।',
      'Is account ko abhi us supplier ka access nahi hai.');
  String get thisAccountIsNotPermittedToAccess => _pick(
      'This account is not permitted to access that application.',
      'इस अकाउंट को उस अर्ज़ी का एक्सेस नहीं है।',
      'Is account ko us arzi ka access nahi hai.');
  String get thisActionIsNotAvailableForYour => _pick(
      'This action is not available for your account.',
      'यह काम आपके अकाउंट के लिए उपलब्ध नहीं है।',
      'Ye kaam aapke account ke liye uplabdh nahi hai.');
  String get thisBuildIsNotConfiguredForProduction => _pick(
      'This build is not configured for production.',
      'यह बिल्ड प्रोडक्शन के लिए सेट नहीं है।',
      'Ye build production ke liye set nahi hai.');
  String get thisDealCouldNotBeVerifiedRefresh => _pick(
      'This deal could not be verified. Refresh deals.',
      'यह डील जांची नहीं जा सकी। डील फिर देखें।',
      'Ye deal check nahi ho saki. Deal phir dekhein.');
  String get thisDealIsNoLongerAvailableFor => _pick(
      'This deal is no longer available for your address. Refresh deals.',
      'यह डील आपके पते के लिए अब उपलब्ध नहीं है। डील फिर देखें।',
      'Ye deal aapke pate ke liye ab uplabdh nahi hai. Deal phir dekhein.');
  String get thisItemOrServiceIsUnavailable => _pick(
      'This item or service is unavailable.',
      'यह चीज़ या सेवा उपलब्ध नहीं है।',
      'Ye cheez ya seva uplabdh nahi hai.');
  String get thisListIsTooLongToLoad => _pick(
      'This list is too long to load completely. Please retry.',
      'यह सूची पूरी लोड करने के लिए बहुत लंबी है। फिर कोशिश करें।',
      'Ye list poori load karne ke liye bahut lambi hai. Phir try karein.');
  String get thisOrderHasNoItemsToReorder => _pick(
      'This order has no items to reorder.',
      'इस ऑर्डर में दोबारा ऑर्डर करने को कोई चीज़ नहीं है।',
      'Is order mein dobara order karne ko koi cheez nahi hai.');
  String get thisPriceQuoteCouldNotBeVerified => _pick(
      'This price quote could not be verified. Check a new price.',
      'यह रेट जांचा नहीं जा सका। नई कीमत देखें।',
      'Ye rate check nahi ho saka. Nayi keemat dekhein.');
  String get thisPriceQuoteExpiredReviewLatestPrices => _pick(
      'This price quote expired. Review the latest prices.',
      'यह रेट खत्म हो गया। ताज़ा कीमतें जांचें।',
      'Ye rate khatam ho gaya. Taaza keematein check karein.');
  String get thisRecordsCashCollectionClaimNotVerified => _pick(
      'This records a cash-collection claim, NOT verified payment. Independent Splyzo finance review is required.',
      'यह कैश वसूली का दावा दर्ज करता है, पक्का पेमेंट नहीं। अलग Splyzo फाइनेंस जांच चाहिए।',
      'Ye cash vasooli ka dawa darj karta hai, pakka payment nahi. Alag Splyzo finance jaanch chahiye.');
  String get thisSavedRevisionIsTooOldTo => _pick(
      'This saved revision is too old to retry safely. Contact support to check its review history.',
      'यह सेव बदलाव सुरक्षित फिर कोशिश के लिए बहुत पुराना है। इसकी जांच जानकारी के लिए सपोर्ट से बात करें।',
      'Ye save badlav surakshit phir try ke liye bahut purana hai. Iski jaanch jaankari ke liye support se baat karein.');
  String get thisSubmissionWillNoLongerBeReviewed => _pick(
      'This submission will no longer be reviewed.',
      'यह जमा अब जांचा नहीं जाएगा।',
      'Ye jama ab check nahi hoga.');
  String get thisSupplierDoesNotBelongToYour => _pick(
      'This supplier does not belong to your verified account.',
      'यह सप्लायर आपके जांचे अकाउंट का नहीं है।',
      'Ye supplier aapke check kiye account ka nahi hai.');
  String get tooManyAttemptsCustomerOtpMayBe => _pick(
      'Too many attempts. Customer OTP may be temporarily locked.',
      'बहुत ज़्यादा कोशिशें। ग्राहक OTP कुछ समय के लिए बंद हो सकता है।',
      'Bahut zyada koshishein. Customer OTP kuch samay ke liye band ho sakta hai.');
  String get tooManyRequestsPleaseWaitAndRetry => _pick(
      'Too many requests. Please wait and retry.',
      'बहुत ज़्यादा मांगें। रुककर फिर कोशिश करें।',
      'Bahut zyada maangein. Rukkar phir try karein.');
  String get turnOnLocationServicesOrSearchManually => _pick(
      'Turn on location services or search manually.',
      'लोकेशन सेवा चालू करें या खुद खोजें।',
      'Location seva chalu karein ya khud khojein.');
  String get unableToConnectCheckYourInternetAnd => _pick(
      'Unable to connect. Check your internet and retry.',
      'जुड़ नहीं सके। इंटरनेट जांचकर फिर कोशिश करें।',
      'Jud nahi sake. Internet check karke phir try karein.');
  String get unableToOpenSecurePaymentRefreshYour => _pick(
      'Unable to open secure payment. Refresh your order before retrying.',
      'सुरक्षित पेमेंट खुल नहीं सका। फिर कोशिश से पहले ऑर्डर फिर देखें।',
      'Surakshit payment khul nahi saka. Phir try se pehle order phir dekhein.');
  String get unableToOpenThisPhotoTryAgain => _pick(
      'Unable to open this photo. Try again.',
      'यह फोटो खुल नहीं सकी। फिर कोशिश करें।',
      'Ye photo khul nahi saki. Phir try karein.');
  String get unableToRemoveSavedOffer => _pick('Unable to remove saved offer.',
      'सेव ऑफर हटाया नहीं जा सका।', 'Save offer hataya nahi ja saka.');
  String get unableToSavePriceTiers => _pick('Unable to save price tiers.',
      'कीमत स्तर सेव नहीं हुए।', 'Keemat star save nahi hue.');
  String get unableToVerifyCurrentCatalogNoStale => _pick(
      'Unable to verify the current catalog. No stale data is displayed.',
      'मौजूदा कैटलॉग जांचा नहीं जा सका। कोई पुरानी जानकारी नहीं दिख रही।',
      'Maujuda catalog check nahi ho saka. Koi puraani jaankari nahi dikh rahi.');
  String get unableToVerifySupplierDashboardResponse => _pick(
      'Unable to verify the supplier dashboard response.',
      'सप्लायर डैशबोर्ड जवाब जांचा नहीं जा सका।',
      'Supplier dashboard jawab check nahi ho saka.');
  String get unableToVerifyYourPhotoSubmissions => _pick(
      'Unable to verify your photo submissions.',
      'आपकी फोटो जमा जांची नहीं जा सकीं।',
      'Aapki photo jama check nahi ho sakin.');
  String get unexpectedApplicationResponseRefreshYourApplicationsBefore => _pick(
      'Unexpected application response. Refresh your applications before trying again.',
      'अर्ज़ी का अनचाहा जवाब। फिर कोशिश से पहले अर्ज़ियां फिर देखें।',
      'Arzi ka anchaha jawab. Phir try se pehle arziyaan phir dekhein.');
  String get unexpectedServiceResponsePleaseRetry => _pick(
      'Unexpected service response. Please retry.',
      'सेवा का अनचाहा जवाब। फिर कोशिश करें।',
      'Seva ka anchaha jawab. Phir try karein.');
  String get unsavedFormsWillBeClosed => _pick('Unsaved forms will be closed.',
      'बिना सेव फॉर्म बंद हो जाएंगे।', 'Bina save form band ho jayenge.');
  String get updateCartQuantity => _pick(
      'Update cart quantity?', 'कार्ट मात्रा बदलें?', 'Cart matra badlein?');
  String get uploadLimitReachedPleaseTryLater => _pick(
      'Upload limit reached. Please try later.',
      'अपलोड सीमा पूरी हो गई। बाद में कोशिश करें।',
      'Upload seema poori ho gayi. Baad mein try karein.');
  String get uploadWasInterruptedCheckYourConnectionAnd => _pick(
      'Upload was interrupted. Check your connection and retry.',
      'अपलोड रुक गया। कनेक्शन जांचकर फिर कोशिश करें।',
      'Upload ruk gaya. Connection check karke phir try karein.');
  String get use80CharactersOrFewerToSearch => _pick(
      'Use 80 characters or fewer to search materials.',
      'मैटेरियल खोजने के लिए 80 या कम अक्षर लिखें।',
      'Material khojne ke liye 80 ya kam akshar likhein.');
  String get useBusinessNameWithLettersOrNumbers => _pick(
      'Use a business name with letters or numbers.',
      'अक्षर या नंबर वाला बिज़नेस नाम लिखें।',
      'Akshar ya number wala business naam likhein.');
  String get useAtLeast8CharactersForYour => _pick(
      'Use at least 8 characters for your review.',
      'अपनी राय के लिए कम से कम 8 अक्षर लिखें।',
      'Apni raay ke liye kam se kam 8 akshar likhein.');
  String get useLettersNumbersSpacesOrHyphenTo => _pick(
      'Use letters, numbers, spaces or a hyphen to search.',
      'खोजने के लिए अक्षर, नंबर, जगह या हाइफन लिखें।',
      'Khojne ke liye akshar, number, jagah ya hyphen likhein.');
  String get verifyActualHandover => _pick('Verify actual handover',
      'असली हैंडओवर जांचें', 'Asli handover check karein');
  String get weCouldNotConfirmSaveCheckYour => _pick(
      'We could not confirm the save. Check your products before making another change.',
      'सेव की पुष्टि नहीं हुई। दूसरा बदलाव करने से पहले प्रोडक्ट जांचें।',
      'Save ki pushti nahi hui. Doosra badlav karne se pehle product check karein.');
  String get withdraw => _pick('Withdraw', 'वापस लें', 'Wapas lein');
  String get withdrawDeliveryConfirmation => _pick(
      'Withdraw delivery confirmation?',
      'डिलीवरी पुष्टि वापस लें?',
      'Delivery pushti wapas lein?');
  String get withdrawPhoto =>
      _pick('Withdraw photo?', 'फोटो वापस लें?', 'Photo wapas lein?');
  String get yourClerkSessionExpiredPleaseSignIn => _pick(
      'Your Clerk session expired. Please sign in again.',
      'आपका Clerk सेशन खत्म हो गया। फिर लॉगिन करें।',
      'Aapka Clerk session khatam ho gaya. Phir login karein.');
  String get yourClerkSessionExpiredVerifyYourAccount => _pick(
      'Your Clerk session expired. Verify your account again.',
      'आपका Clerk सेशन खत्म हो गया। अकाउंट फिर जांचें।',
      'Aapka Clerk session khatam ho gaya. Account phir check karein.');
  String get yourClerkSessionHasExpired => _pick(
      'Your Clerk session has expired.',
      'आपका Clerk सेशन खत्म हो गया है।',
      'Aapka Clerk session khatam ho gaya hai.');
  String get yourClerkSessionNeedsVerificationBeforeLoading => _pick(
      'Your Clerk session needs verification before loading business data.',
      'बिज़नेस जानकारी लोड करने से पहले Clerk सेशन जांच चाहिए।',
      'Business jaankari load karne se pehle Clerk session jaanch chahiye.');
  String get yourAccountAccessHasChangedCheckAccess => _pick(
      'Your account access has changed. Check access again.',
      'आपका अकाउंट एक्सेस बदल गया। एक्सेस फिर जांचें।',
      'Aapka account access badal gaya. Access phir check karein.');
  String get yourAccountChangedOpenNewSuggestion => _pick(
      'Your account changed. Open a new suggestion.',
      'आपका अकाउंट बदल गया। नया सुझाव खोलें।',
      'Aapka account badal gaya. Naya sujhav kholein.');
  String get yourAccountChangedPleaseTryAgain => _pick(
      'Your account changed. Please try again.',
      'आपका अकाउंट बदल गया। फिर कोशिश करें।',
      'Aapka account badal gaya. Phir try karein.');
  String get yourAccountCouldNotBeVerifiedPlease => _pick(
      'Your account could not be verified. Please sign in again.',
      'आपका अकाउंट जांचा नहीं जा सका। फिर लॉगिन करें।',
      'Aapka account check nahi ho saka. Phir login karein.');
  String get yourAccountIsBeingPreparedPleaseRetry => _pick(
      'Your account is being prepared. Please retry in a moment.',
      'आपका अकाउंट तैयार हो रहा है। थोड़ी देर में फिर कोशिश करें।',
      'Aapka account taiyaar ho raha hai. Thodi der mein phir try karein.');
  String get yourAccountIsNotReadyPleaseRetry => _pick(
      'Your account is not ready. Please retry.',
      'आपका अकाउंट तैयार नहीं है। फिर कोशिश करें।',
      'Aapka account taiyaar nahi hai. Phir try karein.');
  String get yourApprovedSupplierMembershipCouldNotBe => _pick(
      'Your approved supplier membership could not be verified.',
      'आपकी मंज़ूर सप्लायर सदस्यता जांची नहीं जा सकी।',
      'Aapki manzoor supplier sadasyata check nahi ho saki.');
  String get yourCartChangedOnAnotherDeviceRefresh => _pick(
      'Your cart changed on another device. Refresh and review it.',
      'आपका कार्ट दूसरे डिवाइस पर बदल गया। फिर देखकर जांचें।',
      'Aapka cart doosre device par badal gaya. Phir dekhkar check karein.');
  String get yourPriceQuoteExpiredCheckLatestPrice => _pick(
      'Your price quote expired. Check the latest price.',
      'आपका रेट खत्म हो गया। ताज़ा कीमत देखें।',
      'Aapka rate khatam ho gaya. Taaza keemat dekhein.');
  String get yourSavedDeliveryAddressIsUnavailableChoose => _pick(
      'Your saved delivery address is unavailable. Choose another address and check any deals again.',
      'आपका सेव डिलीवरी पता उपलब्ध नहीं है। दूसरा पता चुनें और डील फिर जांचें।',
      'Aapka save delivery pata uplabdh nahi hai. Doosra pata chunein aur deal phir check karein.');
  String get yourSessionChangedRefreshToContinue => _pick(
      'Your session changed. Refresh to continue.',
      'आपका सेशन बदल गया। आगे बढ़ने के लिए पेज फिर देखें।',
      'Aapka session badal gaya. Aage badhne ke liye page refresh karein.');
  String get yourSessionExpiredSignInAgain => _pick(
      'Your session expired. Sign in again.',
      'आपका सेशन खत्म हो गया। फिर लॉगिन करें।',
      'Aapka session khatam ho gaya. Phir login karein.');
  String get yourSupplierAccessChangedRecheckPermissionBefore => _pick(
      'Your supplier access changed. Recheck permission before editing.',
      'आपका सप्लायर एक्सेस बदल गया। बदलने से पहले अनुमति फिर जांचें।',
      'Aapka supplier access badal gaya. Badalne se pehle anumati phir check karein.');
  String get yourSupplierAccessHasChangedRecheckYour => _pick(
      'Your supplier access has changed. Recheck your active membership.',
      'आपका सप्लायर एक्सेस बदल गया। चालू सदस्यता फिर जांचें।',
      'Aapka supplier access badal gaya. Chalu sadasyata phir check karein.');
  String get yourSupplierPermissionChangedRecheckAccess => _pick(
      'Your supplier permission changed. Recheck access.',
      'आपकी सप्लायर अनुमति बदल गई। एक्सेस फिर जांचें।',
      'Aapki supplier anumati badal gayi. Access phir check karein.');
  String get yourUnsavedBusinessDetailsWillBeLost => _pick(
      'Your unsaved business details will be lost.',
      'आपकी बिना सेव बिज़नेस जानकारी खो जाएगी।',
      'Aapki bina save business jaankari kho jayegi.');

  String get unableToVerifyDashboardNoPreviousFigures => _pick(
        'Unable to verify the supplier dashboard response. No previous figures are displayed.',
        'सप्लायर डैशबोर्ड जवाब जांचा नहीं जा सका। कोई पुराने आंकड़े नहीं दिख रहे।',
        'Supplier dashboard jawab check nahi ho saka. Koi puraane aankde nahi dikh rahe.',
      );

  String get unableToDeleteAddress => _pick('Unable to delete address.',
      'पता हटाया नहीं जा सका।', 'Pata hataya nahi ja saka.');
  String get couldNotFindYourLocation => _pick('Could not find your location.',
      'आपकी लोकेशन नहीं मिली।', 'Aapki location nahi mili.');
  String get secureSignInCouldNotOpenPlease => _pick(
      'Secure sign-in could not open. Please try again.',
      'सुरक्षित लॉगिन खुल नहीं सका। फिर कोशिश करें।',
      'Surakshit login khul nahi saka. Phir try karein.');
  String get couldNotFindYourLocationSearchBy => _pick(
      'Could not find your location. Search by area or PIN code.',
      'आपकी लोकेशन नहीं मिली। इलाका या PIN कोड से खोजें।',
      'Aapki location nahi mili. Ilaaka ya PIN code se khojein.');
  String get unableToCompleteThisActionPleaseRetry => _pick(
      'Unable to complete this action. Please retry.',
      'यह काम पूरा नहीं हुआ। फिर कोशिश करें।',
      'Ye kaam poora nahi hua. Phir try karein.');
  String get requestedInformationIsUnavailableRefreshToCheck => _pick(
      'The requested information is unavailable. Refresh to check again. If it still cannot be loaded, contact support.',
      'मांगी जानकारी उपलब्ध नहीं है। फिर जांचने के लिए पेज फिर देखें। अगर फिर भी लोड न हो, सपोर्ट से बात करें।',
      'Maangi jaankari uplabdh nahi hai. Phir check karne ke liye page refresh karein. Agar phir bhi load na ho, support se baat karein.');
  String get pleaseTryAgain =>
      _pick('Please try again.', 'फिर कोशिश करें।', 'Phir try karein.');
  String get couldNotLoadPleaseTryAgain => _pick(
      'Could not load. Please try again.',
      'लोड नहीं हुआ। फिर कोशिश करें।',
      'Load nahi hua. Phir try karein.');
  String get cartCouldNotBeRead => _pick('Cart could not be read',
      'कार्ट पढ़ा नहीं जा सका', 'Cart padha nahi ja saka');
  String get couldNotLoadMaterialsTryAgain => _pick(
      'Could not load materials. Try again.',
      'मैटेरियल लोड नहीं हुआ। फिर कोशिश करें।',
      'Material load nahi hua. Phir try karein.');
  String get couldNotAddThisMaterialPleaseTry => _pick(
      'Could not add this material. Please try again.',
      'यह मैटेरियल जोड़ा नहीं जा सका। फिर कोशिश करें।',
      'Ye material joda nahi ja saka. Phir try karein.');
  String get unableToSaveThisOffer => _pick('Unable to save this offer.',
      'यह ऑफर सेव नहीं हुआ।', 'Ye offer save nahi hua.');
  String get signInAgain =>
      _pick('Sign in again', 'फिर लॉगिन करें', 'Phir login karein');
  String get accessUnavailable => _pick(
      'Access unavailable', 'एक्सेस उपलब्ध नहीं है', 'Access uplabdh nahi hai');
  String get thisItemIsUnavailable => _pick('This item is unavailable',
      'यह चीज़ उपलब्ध नहीं है', 'Ye cheez uplabdh nahi hai');
  String get tooManyRequests =>
      _pick('Too many requests', 'बहुत ज़्यादा मांगें', 'Bahut zyada maangein');
  String get serviceTemporarilyUnavailable => _pick(
      'Service temporarily unavailable',
      'सेवा कुछ समय के लिए बंद है',
      'Seva kuch samay ke liye band hai');

  String get recoverPreviousCheckout => _pick('Recover previous checkout?',
      'पिछला चेकआउट वापस लाएं?', 'Pichhla checkout wapas layein?');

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
        'Shipment number: $number',
      );
  String stockQuantityLine(String quantity, String unit) => _pick(
        'Quantity: $quantity $unit',
        'मात्रा: $quantity $unit',
        'Matra: $quantity $unit',
      );
  String fromLine(String name) =>
      _pick('From: $name', 'से: $name', 'Se: $name');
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

  String get checkExactQuantityAndPriceValuesMinimums => _pick(
      'Check exact quantity and price values: minimums must rise and unit prices cannot increase.',
      'सही मात्रा और कीमत जांचें: न्यूनतम बढ़ना चाहिए और यूनिट कीमत बढ़ नहीं सकती।',
      'Sahi matra aur keemat check karein: nayuntam badhna chahiye aur unit keemat badh nahi sakti.');
  String get cancellingReleasesAllocatedWarehouseStockBackTo1230 => _pick(
      'Cancelling releases the allocated warehouse stock back to inventory. Only shipments before dispatch can be cancelled.',
      'रद्द करने से रखा गोदाम स्टॉक वापस इन्वेंटरी में चला जाएगा। सिर्फ डिस्पैच से पहले की शिपमेंट रद्द हो सकती है।',
      'Cancel karne se rakha godam stock wapas inventory mein chala jayega. Sirf dispatch se pehle ki shipment cancel ho sakti hai.');

  /// Every user-facing string, for missing-translation CI checks.

  // Body strings localized in the Neo PR144 language burn: every
  // hard-coded screen literal in customer/vendor/kraveo now reads
  // from here (Hindi / Roman Hinglish / simple English).
  String get cartCouldReadPullRefreshPlace => _pick(
      'Your cart could not be read. Pull to refresh; do not place a new order until it loads.',
      'आपकी टोकरी नहीं पढ़ी जा सकी। नीचे खींचकर फिर देखें; लोड होने तक नया ऑर्डर न करें।',
      'Aapki tokri nahi padhi ja saki. Neeche kheenchkar phir dekhein; load hone tak naya order na karein.');
  String get letSGetConnected =>
      _pick('Let’s get connected', 'चलिए जुड़ते हैं', 'Chaliye judte hain');
  String get chooseDeliverySite => _pick('Choose your delivery site',
      'डिलीवरी की जगह चुनें', 'Delivery ki jagah chunein');
  String get categories2 => _pick('Categories', 'प्रकार', 'Prakaar');
  String get categoriesAppearCatalogPublished => _pick(
      'Categories will appear when the catalog is published.',
      'कैटलॉग छपने पर प्रकार दिखेंगे।',
      'Catalog chhapne par prakaar dikhenge.');
  String resultsLine(Object? a) =>
      _pick('Results for “$a”', '“$a” के नतीजे', '“$a” ke nateeje');
  String get materialPartners => _pick('Your material partners',
      'आपके सामान वाले दुकानदार', 'Aapke samaan wale dukaan-daar');
  String get viewMoreMaterials =>
      _pick('View more materials', 'और सामान देखें', 'Aur samaan dekhein');
  String get littleHelpBigBuild => _pick('A little help for your big build',
      'आपके बड़े काम के लिए थोड़ी मदद', 'Aapke bade kaam ke liye thodi madad');
  String get questionsAboutOrderMaterial => _pick(
      'Questions about an order or material?',
      'ऑर्डर या सामान के बारे में सवाल है?',
      'Order ya samaan ke baare mein sawaal hai?');
  String get photoPending =>
      _pick('Photo pending', 'फोटो बाकी है', 'Photo baaki hai');
  String get categoriesAvailableYet => _pick('No categories available yet.',
      'अभी कोई प्रकार नहीं है।', 'Abhi koi prakaar nahi hai.');
  String get categories3 =>
      _pick('All categories', 'सभी प्रकार', 'Sabhi prakaar');
  String get materials2 => _pick('All materials', 'सभी सामान', 'Sabhi samaan');
  String get group => _pick('All in group', 'समूह में सब', 'Samooh mein sab');
  String get seeMoreMaterials =>
      _pick('See more materials', 'और सामान देखें', 'Aur samaan dekhein');
  String get tFindMaterial => _pick('Can’t find your material?',
      'अपना सामान नहीं मिला?', 'Apna samaan nahi mila?');
  String get tellWhatNeed => _pick('Tell us what you need.',
      'बताइए आपको क्या चाहिए।', 'Bataiye aapko kya chahiye.');
  String get suggestProduct =>
      _pick('Suggest a product', 'प्रोडक्ट सुझाएं', 'Product sujhaye');
  String opensLine(Object? a) =>
      _pick('Opens $a', '$a खुलता है', '$a khulta hai');
  String get deliveryPriceNeedsQuote => _pick(
      'Delivery price needs a quote',
      'डिलीवरी रेट के लिए कोटेशन चाहिए',
      'Delivery rate ke liye quotation chahiye');
  String get deliversArea => _pick('Delivers to your area',
      'आपके इलाके में डिलीवरी करता है', 'Aapke ilaake mein delivery karta hai');
  String get chooseDeliveryAddress => _pick('Choose your delivery address',
      'अपना डिलीवरी पता चुनें', 'Apna delivery pata chunein');
  String get chooseAddress =>
      _pick('Choose address', 'पता चुनें', 'Pata chunein');
  String get searchSupplierName => _pick('Search supplier name',
      'दुकानदार का नाम खोजें', 'Dukaan-daar ka naam khojein');
  String get clearSupplierSearch => _pick('Clear supplier search',
      'दुकानदार खोज साफ करें', 'Dukaan-daar khoj saaf karein');
  String deliveringLine(Object? a) =>
      _pick('Delivering to $a', '$a पर डिलीवरी', '$a par delivery');
  String get changeAddress =>
      _pick('Change address', 'पता बदलें', 'Pata badlein');
  String get matchingSuppliers => _pick('No matching suppliers',
      'कोई दुकानदार नहीं मिला', 'Koi dukaan-daar nahi mila');
  String get previousPage =>
      _pick('Previous page', 'पिछला पेज', 'Pichhla page');
  String get moreSuppliers2 =>
      _pick('More suppliers', 'और दुकानदार', 'Aur dukaan-daar');
  String get nothingHereYet => _pick(
      'Nothing here yet', 'यहां अभी कुछ नहीं है', 'Yahan abhi kuch nahi hai');
  String get buildingMATERIAL =>
      _pick('BUILDING MATERIAL', 'बिल्डिंग सामान', 'Building samaan');
  String get from => _pick('From ', 'शुरुआती रेट ', 'Shuruaati rate ');
  String get showingPreviouslyLoadedResults => _pick(
      'Showing previously loaded results.',
      'पहले लोड हुए नतीजे दिख रहे हैं।',
      'Pehle load hue nateeje dikh rahe hain.');
  String get materialDetails =>
      _pick('Material details', 'सामान की जानकारी', 'Samaan ki jaankari');
  String get viewCart => _pick('View cart', 'टोकरी देखें', 'Tokri dekhein');
  String photoLine(Object? a, Object? b) =>
      _pick('Photo $a of $b', 'फोटो $a / $b', 'Photo $a / $b');
  String fromLine2(Object? a, Object? b) =>
      _pick('From $a / $b', '$a से शुरू / $b', '$a se shuru / $b');
  String weightKgLine(Object? a) =>
      _pick('Weight: $a kg', 'वज़न: $a kg', 'Wazan: $a kg');
  String get couldLoadSizesTryAgain => _pick(
      'Could not load sizes. Try again',
      'आकार लोड नहीं हुए। फिर कोशिश करें',
      'Size load nahi hue. Phir try karein');
  String get chooseSizeType => _pick(
      'Choose size or type', 'आकार या प्रकार चुनें', 'Size ya prakaar chunein');
  String get moreSizesTypes =>
      _pick('More sizes or types', 'और आकार या प्रकार', 'Aur size ya prakaar');
  String get description => _pick('Description', 'जानकारी', 'Jaankari');
  String get specifications =>
      _pick('Specifications', 'पूरी जानकारी', 'Poori jaankari');
  String get returnExchangePolicy => _pick('Return & exchange policy',
      'वापसी और बदलने के नियम', 'Wapsi aur badalne ke niyam');
  String get aboutProduct => _pick('About this product',
      'इस प्रोडक्ट के बारे में', 'Is product ke baare mein');
  String get descriptionBeenPublishedYet => _pick(
      'No description has been published yet.',
      'अभी कोई जानकारी नहीं छपी है।',
      'Abhi koi jaankari nahi chhapi hai.');
  String get showLess => _pick('Show less', 'कम दिखाएं', 'Kam dikhayein');
  String get readMore => _pick('Read more', 'और पढ़ें', 'Aur padhein');
  String get specificationsBeenPublishedYet => _pick(
      'No specifications have been published yet.',
      'अभी कोई पूरी जानकारी नहीं छपी है।',
      'Abhi koi poori jaankari nahi chhapi hai.');
  String get yes => _pick('Yes', 'हाँ', 'Haan');
  String get no => _pick('No', 'नहीं', 'Nahi');
  String get chooseSupplierOfferViewReturnTerms => _pick(
      'Choose a supplier offer to view its return terms.',
      'वापसी नियम देखने के लिए दुकानदार का रेट चुनें।',
      'Wapsi niyam dekhne ke liye dukaan-daar ka rate chunein.');
  String get couldLoadOffersTryAgain => _pick(
      'Could not load offers. Try again',
      'रेट लोड नहीं हुए। फिर कोशिश करें',
      'Rate load nahi hue. Phir try karein');
  String get supplierOwnPricePackSizeOrder => _pick(
      'Each supplier has its own price, pack size and order quantity. Delivery is checked separately.',
      'हर दुकानदार का अपना रेट, पैक आकार और ऑर्डर मात्रा है। डिलीवरी अलग से जांची जाती है।',
      'Har dukaan-daar ka apna rate, pack size aur order matra hai. Delivery alag se check hoti hai.');
  String get moreSupplierOffersExistButCould => _pick(
      'More supplier offers exist, but we could not load the complete list. Your saved offer may still be available; choose only from the offers shown or try again.',
      'और दुकानदार रेट हैं, लेकिन पूरी सूची लोड नहीं हुई। आपका सेव रेट मिल सकता है; सिर्फ दिख रहे रेट में से चुनें या फिर कोशिश करें।',
      'Aur dukaan-daar rate hain, lekin poori list load nahi hui. Aapka save rate mil sakta hai; sirf dikh rahe rate mein se chunein ya phir try karein.');
  String get savedSupplierOfferUnavailableChooseAnother => _pick(
      'Your saved supplier offer is unavailable. Choose another offer explicitly.',
      'आपका सेव दुकानदार रेट नहीं मिल रहा। दूसरा रेट खुद चुनें।',
      'Aapka save dukaan-daar rate nahi mil raha. Dusra rate khud chunein.');
  String packLine(Object? a, Object? b, Object? c) =>
      _pick('$a / $b · Pack $c', '$a / $b · पैक $c', '$a / $b · Pack mein $c');
  String get moreMaterialDetailsMayAvailableNext => _pick(
      'More material details may be available after the next update.',
      'अगले अपडेट के बाद सामान की और जानकारी मिल सकती है।',
      'Agale update ke baad samaan ki aur jaankari mil sakti hai.');
  String fromLine3(Object? a) => _pick('From $a', '$a से शुरू', '$a se shuru');
  String quantityLine(Object? a) =>
      _pick('Quantity: $a', 'मात्रा: $a', 'Matra: $a');
  String get dismissCartMessage => _pick('Dismiss cart message',
      'टोकरी संदेश बंद करें', 'Tokri message band karein');
  String get material => _pick('Material', 'सामान', 'Samaan');
  String get chooseDeliveryAddressFirst => _pick(
      'Choose your delivery address first.',
      'पहले अपना डिलीवरी पता चुनें।',
      'Pehle apna delivery pata chunein.');
  String get requestSupplierQuotationDelivery => _pick(
      'Request a supplier quotation for this delivery.',
      'इस डिलीवरी के लिए दुकानदार से रेट मांगें।',
      'Is delivery ke liye dukaan-daar se rate maangein.');
  String get quantityAvailableDirectDeliveryCheckStock => _pick(
      'This quantity is not available for direct delivery. Check stock, store hours and address.',
      'यह मात्रा सीधी डिलीवरी के लिए नहीं है। स्टॉक, दुकान समय और पता जांचें।',
      'Ye matra seedhi delivery ke liye nahi hai. Stock, dukaan samay aur pata check karein.');
  String get cartQuantityUpdated => _pick(
      'Cart quantity updated', 'टोकरी मात्रा बदल गई', 'Tokri matra badal gayi');
  String get addedCart => _pick('Added to your cart', 'आपकी टोकरी में डाल दिया',
      'Aapki tokri mein daal diya');
  String get approvedSupplier =>
      _pick('Approved supplier', 'मंज़ूर दुकानदार', 'Manzoor dukaan-daar');
  String get saveOffer =>
      _pick('Save offer', 'रेट सेव करें', 'Rate save karein');
  String minimumIncrementsLine(Object? a, Object? b, Object? c) => _pick(
      'Minimum $a $b · increments of $c',
      'कम से कम $a $b · $c के कदम में',
      'Kam se kam $a $b · $c ke kadam mein');
  String get taxIncluded =>
      _pick('Tax included', 'टैक्स शामिल है', 'Tax shamil hai');
  String get taxCalculatedCheckout => _pick('Tax calculated at checkout',
      'टैक्स चेकआउट पर जुड़ेगा', 'Tax checkout par judega');
  String unitLine(Object? a, Object? b, Object? c) => _pick(
      '$a+ $b: $c per unit', '$a+ $b: $c प्रति इकाई', '$a+ $b: $c prati ikai');
  String get selectedQuantityWasRestoredReviewSupplier => _pick(
      'Your selected quantity was restored. Review the supplier, stock and delivery address before adding it to your cart.',
      'आपकी चुनी मात्रा वापस आ गई। टोकरी में डालने से पहले दुकानदार, स्टॉक और डिलीवरी पता जांचें।',
      'Aapki chuni matra wapas aa gayi. Tokri mein daalne se pehle dukaan-daar, stock aur delivery pata check karein.');
  String get checkingStockDelivery => _pick(
      'Checking stock and delivery…',
      'स्टॉक और डिलीवरी जांच रहे हैं…',
      'Stock aur delivery check kar rahe hain…');
  String get couldCheckAvailabilityTryAgain => _pick(
      'Could not check availability. Try again',
      'उपलब्धता जांच नहीं हुई। फिर कोशिश करें',
      'Uplabdhata check nahi hui. Phir try karein');
  String get deliveryConfirmedCheckout => _pick(
      'Delivery is confirmed at checkout.',
      'डिलीवरी चेकआउट पर पक्की होगी।',
      'Delivery checkout par pakki hogi.');
  String get chooseDeliveryAddressCheckAvailability => _pick(
      'Choose delivery address to check availability',
      'उपलब्धता जांचने के लिए डिलीवरी पता चुनें',
      'Uplabdhata check karne ke liye delivery pata chunein');
  String get stockQuantity => _pick('In stock for this quantity',
      'इस मात्रा के लिए स्टॉक है', 'Is matra ke liye stock hai');
  String get enoughStock =>
      _pick('Not enough stock', 'स्टॉक कम है', 'Stock kam hai');
  String get stockVerified => _pick(
      'Stock not verified', 'स्टॉक जांचा नहीं गया', 'Stock check nahi hua');
  String get openNow => _pick('Open now', 'अभी खुला है', 'Abhi khula hai');
  String get storeClosed =>
      _pick('Store closed', 'दुकान बंद है', 'Dukaan band hai');
  String get openingHoursVerified => _pick('Opening hours not verified',
      'खुलने का समय जांचा नहीं गया', 'Khulne ka samay check nahi hua');
  String get deliversSelectedAddress => _pick('Delivers to selected address',
      'चुने पते पर डिलीवरी करता है', 'Chune pate par delivery karta hai');
  String get deliverSelectedAddress => _pick(
      'Does not deliver to selected address',
      'चुने पते पर डिलीवरी नहीं करता',
      'Chune pate par delivery nahi karta');
  String get deliveryAreaVerified => _pick('Delivery area not verified',
      'डिलीवरी इलाका जांचा नहीं गया', 'Delivery ilaaka check nahi hua');
  String get askSupplierDeliveryQuotation => _pick(
      'Ask the supplier for a delivery quotation',
      'दुकानदार से डिलीवरी रेट मांगें',
      'Dukaan-daar se delivery rate maangein');
  String get deliveryTimeMustConfirmedSupplier => _pick(
      'Delivery time must be confirmed by the supplier.',
      'डिलीवरी समय दुकानदार को पक्का करना होगा।',
      'Delivery samay dukaan-daar ko pakka karna hoga.');
  String get checkAgain =>
      _pick('Check again', 'फिर जांचें', 'Phir check karein');
  String get decreaseQuantity2 =>
      _pick('Decrease quantity', 'मात्रा घटाएं', 'Matra ghatayein');
  String get increaseQuantity2 =>
      _pick('Increase quantity', 'मात्रा बढ़ाएं', 'Matra badhayein');
  String get supplierDirectoryTemporarilyUnavailable => _pick(
      'Supplier directory is temporarily unavailable.',
      'दुकानदार सूची अभी नहीं मिल रही।',
      'Dukaan-daar list abhi nahi mil rahi.');
  String get supplierStorefrontsAppearMaterialsBecomeAvailable => _pick(
      'Supplier storefronts will appear as materials become available.',
      'सामान उपलब्ध होने पर दुकानदार दिखेंगे।',
      'Samaan uplabdh hone par dukaan-daar dikhenge.');
  String get viewMaterials =>
      _pick('View materials  ↗', 'सामान देखें  ↗', 'Samaan dekhein  ↗');
  String get checkingSimilarMaterials => _pick(
      'Checking similar materials…',
      'मिलता-जुलता सामान जांच रहे हैं…',
      'Milta-julta samaan check kar rahe hain…');
  String get couldLoadSimilarMaterialsTryAgain => _pick(
      'Could not load similar materials. Try again',
      'मिलता-जुलता सामान लोड नहीं हुआ। फिर कोशिश करें',
      'Milta-julta samaan load nahi hua. Phir try karein');
  String get similarProducts =>
      _pick('Similar products', 'मिलते-जुलते प्रोडक्ट', 'Milte-julte product');
  String get pricesDeliveryCheckedAddressChooseOffer => _pick(
      'Prices and delivery are checked for your address when you choose an offer.',
      'रेट चुनने पर आपके पते के लिए रेट और डिलीवरी जांचे जाते हैं।',
      'Rate chunne par aapke pate ke liye rate aur delivery check hote hain.');
  String get moreSimilarMaterials => _pick('No more similar materials.',
      'और मिलता-जुलता सामान नहीं है।', 'Aur milta-julta samaan nahi hai.');
  String get previousSimilarMaterials => _pick('Previous similar materials',
      'पिछला मिलता-जुलता सामान', 'Pichhla milta-julta samaan');
  String get moreSimilarMaterials2 => _pick('More similar materials',
      'और मिलता-जुलता सामान', 'Aur milta-julta samaan');
  String get cart2 => _pick('Your cart', 'आपकी टोकरी', 'Aapki tokri');
  String get chooseDeliveryAddressCheckout => _pick(
      'Choose a delivery address before checkout',
      'चेकआउट से पहले डिलीवरी पता चुनें',
      'Checkout se pehle delivery pata chunein');
  String deliverLine(Object? a) =>
      _pick('Deliver to $a', '$a पर डिलीवरी', '$a par delivery');
  String get checkPreviousOrder => _pick('Check previous order',
      'पिछला ऑर्डर जांचें', 'Pichhla order check karein');
  String get cartEmpty => _pick(
      'Your cart is empty', 'आपकी टोकरी खाली है', 'Aapki tokri khaali hai');
  String get browseMaterials =>
      _pick('Browse materials', 'सामान देखें', 'Samaan dekhein');
  String get dealSelectedFinalDiscountCheckedCheckout => _pick(
      'Deal selected. Final discount checked at checkout.',
      'डील चुनी गई। अंतिम छूट चेकआउट पर जांची जाएगी।',
      'Deal chuni gayi. Antim chhoot checkout par check hogi.');
  String get chooseDeliveryAddress2 => _pick(
      'Choose delivery address', 'डिलीवरी पता चुनें', 'Delivery pata chunein');
  String get deliveryTaxesActiveDealDiscountsConfirmed => _pick(
      'Delivery, taxes and any active deal discounts are confirmed in the final price. Only discounts shown at checkout apply.',
      'डिलीवरी, टैक्स और चालू डील छूट अंतिम रेट में पक्के होंगे। सिर्फ चेकआउट पर दिखी छूट लागू होगी।',
      'Delivery, tax aur chalu deal chhoot antim rate mein pakke honge. Sirf checkout par dikhi chhoot lagu hogi.');
  String get reviewCheckout =>
      _pick('Review checkout', 'चेकआउट जांचें', 'Checkout check karein');
  String get currentlyUnavailable => _pick(
      'Currently unavailable', 'अभी उपलब्ध नहीं है', 'Abhi uplabdh nahi hai');
  String get updateQuantity =>
      _pick('Update quantity', 'मात्रा बदलें', 'Matra badlein');
  String get saveQuantity =>
      _pick('Save quantity', 'मात्रा सेव करें', 'Matra save karein');
  String get checkout => _pick('Checkout', 'चेकआउट', 'Checkout karein');
  String get confirmDeliverySiteReviewOrder => _pick(
      'Confirm your delivery site and review your order.',
      'अपनी डिलीवरी जगह पक्की करें और ऑर्डर जांचें।',
      'Apni delivery jagah pakki karein aur order check karein.');
  String get addDeliveryAddress => _pick('Add your delivery address',
      'अपना डिलीवरी पता जोड़ें', 'Apna delivery pata jodein');
  String get addAddress => _pick('Add address', 'पता जोड़ें', 'Pata jodein');
  String get linkedConstructionSite => _pick(
      'Linked construction site', 'जुड़ी निर्माण साइट', 'Judi nirmaan site');
  String get selectedSite => _pick('Selected site', 'चुनी साइट', 'Chuni site');
  String get removeSiteLink =>
      _pick('Remove site link', 'साइट लिंक हटाएं', 'Site link hatayein');
  String get linkConstructionSiteOptional => _pick(
      'Link a construction site (optional)',
      'निर्माण साइट जोड़ें (वैकल्पिक)',
      'Nirmaan site jodein (optional)');
  String get changeLinkedSite =>
      _pick('Change linked site', 'जुड़ी साइट बदलें', 'Judi site badlein');
  String get chooseConstructionSite => _pick('Choose a construction site',
      'निर्माण साइट चुनें', 'Nirmaan site chunein');
  String get linkedSite =>
      _pick('No linked site', 'कोई जुड़ी साइट नहीं', 'Koi judi site nahi');
  String get createSitesProfile => _pick('Create sites from your profile.',
      'अपनी प्रोफ़ाइल से साइट बनाएं।', 'Apni profile se site banayein.');
  String get dailyDeals => _pick('Daily deals', 'रोज़ की डील', 'Roz ki deal');
  String get selectedDealsApplyOriginalDeliveryAddress => _pick(
      'Selected deals apply only to their original delivery address.',
      'चुनी डील सिर्फ अपने मूल डिलीवरी पते पर लागू होती है।',
      'Chuni deal sirf apne mool delivery pate par lagu hoti hai.');
  String get selectedDealCouldVerifiedTurnDeals => _pick(
      'A selected deal could not be verified. Turn deals off or open deals again.',
      'चुनी डील जांची नहीं जा सकी। डील बंद करें या डील फिर खोलें।',
      'Chuni deal check nahi ho saki. Deal band karein ya deal phir kholein.');
  String get applySelectedDailyDeals => _pick('Apply selected daily deals',
      'चुनी रोज़ डील लागू करें', 'Chuni roz deal lagu karein');
  String get finalPriceQuantityLimitsVerifiedCheckout => _pick(
      'Final price and quantity limits are verified at checkout. Coupons cannot be combined.',
      'अंतिम रेट और मात्रा सीमा चेकआउट पर जांची जाती है। कूपन एक साथ नहीं लग सकते।',
      'Antim rate aur matra seema checkout par check hoti hai. Coupon ek saath nahi lag sakte.');
  String get promotion => _pick('Promotion', 'ऑफर', 'Offer');
  String get promotionCodeOptional => _pick('Promotion code (optional)',
      'ऑफर कोड (वैकल्पिक)', 'Offer code (optional)');
  String get deliveryPriceNeedsConfirmation => _pick(
      'Delivery price needs confirmation',
      'डिलीवरी रेट पक्का करना है',
      'Delivery rate pakka karna hai');
  String get supplierCannotProvideAutomaticDeliveryPrice => _pick(
      'A supplier cannot provide an automatic delivery price for this address. Your cart is saved. Choose another address or request a freight-inclusive quotation.',
      'दुकानदार इस पते के लिए अपने आप डिलीवरी रेट नहीं दे सकता। आपकी टोकरी सेव है। दूसरा पता चुनें या भाड़ा समेत कोटेशन मांगें।',
      'Dukaan-daar is pate ke liye apne aap delivery rate nahi de sakta. Aapki tokri save hai. Dusra pata chunein ya bhaada samet quotation maangein.');
  String get requestFreightQuote => _pick('Request a freight quote',
      'भाड़ा कोटेशन मांगें', 'Bhaada quotation maangein');
  String get addRequiredMaterialsSelectDeliverySite => _pick(
      'Add the required materials and select your delivery site in the quotation request.',
      'कोटेशन मांग में ज़रूरी सामान जोड़ें और डिलीवरी जगह चुनें।',
      'Quotation maang mein zaroori samaan jodein aur delivery jagah chunein.');
  String get orderSummary =>
      _pick('Order summary', 'ऑर्डर सारांश', 'Order saaraansh');
  String get priceQuoteCouldVerifiedCheckNew => _pick(
      'This price quote could not be verified. Check a new price before placing the order.',
      'यह रेट कोटेशन जांचा नहीं जा सका। ऑर्डर करने से पहले नया रेट जांचें।',
      'Ye rate quotation check nahi ho saka. Order karne se pehle naya rate check karein.');
  String get supplierMustConfirmDeliveryWindowPlace => _pick(
      'Each supplier must confirm a delivery window before you can place the order.',
      'ऑर्डर करने से पहले हर दुकानदार को डिलीवरी समय पक्का करना होगा।',
      'Order karne se pehle har dukaan-daar ko delivery samay pakka karna hoga.');
  String get deliveryWindowWasWithdrawnExpiredCheck => _pick(
      'A delivery window was withdrawn or has expired. Check the price again. Each supplier will need to confirm a new delivery window.',
      'डिलीवरी समय वापस लिया गया या खत्म हो गया। रेट फिर जांचें। हर दुकानदार को नया डिलीवरी समय पक्का करना होगा।',
      'Delivery samay wapas liya gaya ya khatam ho gaya. Rate phir check karein. Har dukaan-daar ko naya delivery samay pakka karna hoga.');
  String get supplierDelivery =>
      _pick('Supplier delivery', 'दुकानदार डिलीवरी', 'Dukaan-daar delivery');
  String get deliveryWindowWithdrawnSupplier => _pick(
      'Delivery window withdrawn by supplier',
      'दुकानदार ने डिलीवरी समय वापस लिया',
      'Dukaan-daar ne delivery samay wapas liya');
  String get deliveryWindowLongerValid => _pick(
      'Delivery window no longer valid',
      'डिलीवरी समय अब मान्य नहीं है',
      'Delivery samay ab maanya nahi hai');
  String get waitingSupplierConfirmation => _pick(
      'Waiting for supplier confirmation',
      'दुकानदार पुष्टि का इंतज़ार है',
      'Dukaan-daar pushti ka intezaar hai');
  String get checkDeliveryWindows => _pick('Check delivery windows',
      'डिलीवरी समय जांचें', 'Delivery samay check karein');
  String get checkNewPrice =>
      _pick('Check a new price', 'नया रेट जांचें', 'Naya rate check karein');
  String get deliveryConfirmationLongerValid => _pick(
      'Delivery confirmation is no longer valid. ',
      'डिलीवरी पुष्टि अब मान्य नहीं है। ',
      'Delivery pushti ab maanya nahi hai. ');
  String get checkLatestWindowsWindowWas => _pick(
      'Check the latest windows. If a window was ',
      'नए समय देखें। अगर कोई समय ',
      'Naye samay dekhein. Agar koi samay ');
  String get withdrawnExpiredCheckPrice => _pick(
      'withdrawn or expired, check the price ',
      'वापस लिया गया या खत्म हुआ, तो रेट फिर ',
      'wapas liya gaya ya khatam hua, to rate phir ');
  String get againConfirmNewDeliveryWindows => _pick(
      'again and confirm new delivery windows.',
      'जांचें और नए डिलीवरी समय पक्के करें।',
      'check karein aur naye delivery samay pakke karein.');
  String get acceptedSupplierQuotation => _pick('Accepted supplier quotation',
      'माना हुआ दुकानदार कोटेशन', 'Maana hua dukaan-daar quotation');
  String get acceptedQuotationFixesMaterialFreightAmounts => _pick(
      'The accepted quotation fixes the material and freight amounts. Delivery eligibility is rechecked for this address.',
      'माना कोटेशन सामान और भाड़ा रकम पक्की करता है। इस पते के लिए डिलीवरी फिर जांची जाती है।',
      'Maana quotation samaan aur bhaada rakam pakki karta hai. Is pate ke liye delivery phir check hoti hai.');
  String get placeQuotedOrder => _pick(
      'Place quoted order', 'कोटेशन ऑर्डर करें', 'Quotation order karein');
  String regularPriceLine(Object? a) =>
      _pick('Regular price: $a', 'आम रेट: $a', 'Aam rate: $a');
  String minimumMaximumLine(Object? a, Object? b) => _pick(
      'Minimum $a · Maximum $b',
      'कम से कम $a · ज़्यादा से ज़्यादा $b',
      'Kam se kam $a · Zyada se zyada $b');
  String endsISTLine(Object? a, Object? b) =>
      _pick('Ends $a, $b IST', '$a $b IST पर खत्म', '$a $b IST par khatam');
  String get otherSizesTypesAvailableDealPrice => _pick(
      'Other sizes or types are available. This deal price is for the size shown.',
      'अन्य आकार या प्रकार उपलब्ध हैं। यह डील रेट दिख रहे आकार के लिए है।',
      'Anya size ya prakaar uplabdh hain. Ye deal rate dikh rahe size ke liye hai.');
  String supplierMinimumOrderLine(Object? a) => _pick(
      'Supplier minimum order: $a',
      'दुकानदार कम से कम ऑर्डर: $a',
      'Dukaan-daar kam se kam order: $a');
  String get finalDiscountDeliveryConfirmedCheckout => _pick(
      'Final discount and delivery confirmed at checkout.',
      'अंतिम छूट और डिलीवरी चेकआउट पर पक्की होगी।',
      'Antim chhoot aur delivery checkout par pakki hogi.');
  String get dealEnded =>
      _pick('Deal ended', 'डील खत्म हो गई', 'Deal khatam ho gayi');
  String get chooseDealQuantity =>
      _pick('Choose deal quantity', 'डील मात्रा चुनें', 'Deal matra chunein');
  String requiredLine(Object? a) =>
      _pick('$a, required', '$a, ज़रूरी है', '$a, zaroori hai');
  String couldLoadLine(Object? a) =>
      _pick('Could not load $a', '$a लोड नहीं हुआ', '$a load nahi hua');
  String get page => _pick('this page', 'यह पेज', 'ye page');
  String get nextProjectStartsHere => _pick(
      'Your next project starts here',
      'आपका अगला प्रोजेक्ट यहां से शुरू होता है',
      'Aapka agla project yahan se shuru hota hai');
  String get signManageCartOrdersDeliverySites => _pick(
      'Sign in to manage your cart, orders and delivery sites.',
      'अपनी टोकरी, ऑर्डर और डिलीवरी जगह संभालने के लिए लॉगिन करें।',
      'Apni tokri, order aur delivery jagah sambhalne ke liye login karein.');
  String get signSecurely => _pick(
      'Sign in securely', 'सुरक्षित लॉगिन करें', 'Surakshit login karein');
  String get discount => _pick('Discount', 'छूट', 'Chhoot');
  String get tax => _pick('Tax', 'टैक्स', 'Tax (taiks)');
  String get delivery => _pick('Delivery', 'डिलीवरी', 'Delivery (pahunchaana)');
  String get total => _pick('Total', 'कुल', 'Kul');
  String get confirmDeliveryCityPINCode => _pick(
      'Confirm your delivery city and PIN code.',
      'अपना डिलीवरी शहर और PIN कोड पक्का करें।',
      'Apna delivery sheher aur PIN code pakka karein.');
  String get locationFoundCheckDetailsContinuing => _pick(
      'Location found. Check the details before continuing.',
      'लोकेशन मिल गई। आगे बढ़ने से पहले जानकारी जांचें।',
      'Location mil gayi. Aage badhne se pehle jaankari check karein.');
  String get chooseDeliveryLocation => _pick('Choose delivery location',
      'डिलीवरी लोकेशन चुनें', 'Delivery location chunein');
  String get chooseCityAreaEnterPINCode => _pick(
      'Choose your city and area or enter your PIN code.',
      'अपना शहर और इलाका चुनें या PIN कोड डालें।',
      'Apna sheher aur ilaaka chunein ya PIN code daalein.');
  String get findingLocation => _pick('Finding your location…',
      'आपकी लोकेशन खोज रहे हैं…', 'Aapki location khoj rahe hain…');
  String get chooseSavedAddress =>
      _pick('Choose a saved address', 'सेव पता चुनें', 'Save pata chunein');
  String get couldLoadCitiesRetry => _pick(
      'Could not load cities. Retry',
      'शहर लोड नहीं हुए। फिर कोशिश करें',
      'Sheher load nahi hue. Phir try karein');
  String get deliveryCitiesAvailableYet => _pick(
      'No delivery cities are available yet.',
      'अभी कोई डिलीवरी शहर उपलब्ध नहीं है।',
      'Abhi koi delivery sheher uplabdh nahi hai.');
  String get searchAreaEnterLocality => _pick('Search area or enter locality',
      'इलाका खोजें या मोहल्ला लिखें', 'Ilaaka khojein ya mohalla likhein');
  String get retryAreaSearch => _pick(
      'Retry area search', 'इलाका खोज फिर करें', 'Ilaaka khoj phir karein');
  String get showingFirstMatchingAreasTypeMore => _pick(
      'Showing the first 5 matching areas. Type more of the area name or PIN code to narrow the list.',
      'पहले 5 मिलते इलाके दिख रहे हैं। सूची छोटी करने के लिए इलाका नाम या PIN कोड और लिखें।',
      'Pehle 5 milte ilaake dikh rahe hain. List chhoti karne ke liye ilaaka naam ya PIN code aur likhein.');
  String get checkDeliveryAvailabilityConfirmFullAddress => _pick(
      'We check delivery availability after you confirm your full address.',
      'पूरा पता पक्का करने के बाद हम डिलीवरी उपलब्धता जांचते हैं।',
      'Poora pata pakka karne ke baad hum delivery uplabdhata check karte hain.');
  String get signSaveAddress => _pick('Sign in to save address',
      'पता सेव करने के लिए लॉगिन करें', 'Pata save karne ke liye login karein');
  String get backLocationOptions => _pick('Back to location options',
      'लोकेशन विकल्पों पर वापस', 'Location vikalpon par wapas');
  String get browseNow => _pick('Browse for now', 'अभी देखें', 'Abhi dekhein');
  String get chooseDeliveryLocationSeeAvailableMaterials => _pick(
      'Choose a delivery location to see available materials and offers.',
      'उपलब्ध सामान और ऑफर देखने के लिए डिलीवरी लोकेशन चुनें।',
      'Uplabdh samaan aur offer dekhne ke liye delivery location chunein.');
  String get chooseLocation =>
      _pick('Choose location', 'लोकेशन चुनें', 'Location chunein');
  String loadingLine(Object? a) =>
      _pick('Loading $a…', '$a लोड हो रहा है…', '$a load ho raha hai…');
  String get sectionAvailableCurrentService => _pick(
      'This section is not available on the current service.',
      'यह हिस्सा मौजूदा सेवा पर उपलब्ध नहीं है।',
      'Ye hissa maujuda seva par uplabdh nahi hai.');
  String get basedVerifiedDeliveredOrdersLastDays => _pick(
      'Based on verified delivered orders in the last 30 days.',
      'पिछले 30 दिनों के जांचे डिलीवर ऑर्डर पर आधारित।',
      'Pichhle 30 dinon ke check kiye deliver order par aadharit.');
  String get couldLoadTryAgain => _pick('Could not load. Try again',
      'लोड नहीं हुआ। फिर कोशिश करें', 'Load nahi hua. Phir try karein');
  String get chooseDeliveryArea => _pick(
      'Choose delivery area', 'डिलीवरी इलाका चुनें', 'Delivery ilaaka chunein');
  String get verifiedDeliveryAreaAddress => _pick(
      'No verified delivery area for this address.',
      'इस पते के लिए कोई जांचा डिलीवरी इलाका नहीं है।',
      'Is pate ke liye koi check kiya delivery ilaaka nahi hai.');
  String availableAreaRightNowLine(Object? a) => _pick(
      'No $a available for this area right now.',
      'इस इलाके के लिए अभी कोई $a उपलब्ध नहीं है।',
      'Is ilaake ke liye abhi koi $a uplabdh nahi hai.');
  String seeLine(Object? a) =>
      _pick('See all $a', 'सभी $a देखें', 'Sabhi $a dekhein');
  String get deliveryAddressChangedOpenSectionAgain => _pick(
      'Delivery address changed. Open this section again.',
      'डिलीवरी पता बदल गया। यह हिस्सा फिर खोलें।',
      'Delivery pata badal gaya. Ye hissa phir kholein.');
  String get moreMaterials => _pick('More materials', 'और सामान', 'Aur samaan');
  String get dealsRightNow =>
      _pick('No deals right now', 'अभी कोई डील नहीं', 'Abhi koi deal nahi');
  String get everyOrderEveryShipmentOnePlace => _pick(
      'Every order. Every shipment. All in one place.',
      'हर ऑर्डर। हर शिपमेंट। सब एक जगह।',
      'Har order. Har shipment. Sab ek jagah.');
  String get firstOrderAwaits => _pick(
      'Your first order awaits',
      'आपका पहला ऑर्डर इंतज़ार कर रहा है',
      'Aapka pehla order intezaar kar raha hai');
  String supplierOrdersLine(Object? a) =>
      _pick('$a supplier orders', '$a दुकानदार ऑर्डर', '$a dukaan-daar order');
  String get orderDetails =>
      _pick('Order details', 'ऑर्डर जानकारी', 'Order jaankari');
  String get fullOrderReference =>
      _pick('Full order reference', 'पूरा ऑर्डर नंबर', 'Poora order number');
  String get resumeExistingPayment => _pick('Resume existing payment',
      'मौजूदा पेमेंट फिर शुरू करें', 'Maujuda payment phir shuru karein');
  String get completeOrder => _pick(
      'Complete your order', 'अपना ऑर्डर पूरा करें', 'Apna order poora karein');
  String get card => _pick('Card', 'कार्ड', 'Card se');
  String get netBanking =>
      _pick('Net banking', 'नेट बैंकिंग', 'Net banking se');
  String availableLine(Object? a) =>
      _pick('$a (not available)', '$a (उपलब्ध नहीं)', '$a (uplabdh nahi)');
  String get cashDeliveryAvailableRightNow => _pick(
      'Cash on delivery is not available right now.',
      'डिलीवरी पर कैश अभी उपलब्ध नहीं है।',
      'Delivery par cash abhi uplabdh nahi hai.');
  String get paymentWindowClosedServerConfirmedPayment => _pick(
      'Payment window closed. Your server-confirmed payment status is shown on this order.',
      'पेमेंट समय बंद हो गया। इस ऑर्डर पर आपकी सर्वर-पक्की पेमेंट स्थिति दिख रही है।',
      'Payment samay band ho gaya. Is order par aapki server-pakki payment sthiti dikh rahi hai.');
  String get materialsSuppliers => _pick(
      'Materials & suppliers', 'सामान और दुकानदार', 'Samaan aur dukaan-daar');
  String supplierOrderLine(Object? a) =>
      _pick('Supplier order $a', 'दुकानदार ऑर्डर $a', 'Dukaan-daar order $a');
  String quotedFreightLine(Object? a) =>
      _pick('Quoted freight: $a', 'कोटेशन भाड़ा: $a', 'Quotation bhaada: $a');
  String get requestReturn =>
      _pick('Request a return', 'वापसी मांगें', 'Wapsi maangein');
  String get reviewSupplier => _pick(
      'Review a supplier', 'दुकानदार को राय दें', 'Dukaan-daar ko raay dein');
  String get trackShipments =>
      _pick('Track shipments', 'शिपमेंट देखें', 'Shipment dekhein');
  String get priceBreakdown =>
      _pick('Price breakdown', 'रेट विवरण', 'Rate vivaran');
  String get deliveryAddress2 =>
      _pick('Delivery address', 'डिलीवरी पता', 'Delivery pata');
  String get reviewItemsReorder => _pick('Review items for reorder',
      'फिर ऑर्डर के लिए आइटम जांचें', 'Phir order ke liye item check karein');
  String get checkingOrderRecords => _pick('Checking order records…',
      'ऑर्डर रिकॉर्ड जांच रहे हैं…', 'Order record check kar rahe hain…');
  String get couldCheckRecords => _pick('Could not check records',
      'रिकॉर्ड जांच नहीं हुए', 'Record check nahi hue');
  String get cancelUnpaidOrder => _pick('Cancel unpaid order',
      'बिना पेमेंट ऑर्डर रद्द करें', 'Bina payment order cancel karein');
  String get paymentAttempts =>
      _pick('Payment attempts', 'पेमेंट कोशिशें', 'Payment koshishein');
  String get paymentWindowResponseConfirmationProviderVerified => _pick(
      'A payment-window response is not confirmation. Only provider-verified payments update your order.',
      'पेमेंट-समय जवाब पुष्टि नहीं है। सिर्फ जांचा पेमेंट आपके ऑर्डर को बदलता है।',
      'Payment-samay jawab pushti nahi hai. Sirf check kiya payment aapke order ko badalta hai.');
  String get paymentAttemptsYet => _pick('No payment attempts yet',
      'अभी कोई पेमेंट कोशिश नहीं', 'Abhi koi payment koshish nahi');
  String get cancelPaymentSession => _pick('Cancel payment session',
      'पेमेंट सेशन रद्द करें', 'Payment session cancel karein');
  String get shipmentTracking =>
      _pick('Shipment tracking', 'शिपमेंट जानकारी', 'Shipment jaankari');
  String get supplierManagesDeliveryShipmentBelowOwn => _pick(
      'Your supplier manages delivery. Each shipment below has its own progress.',
      'आपका दुकानदार डिलीवरी संभालता है। नीचे हर शिपमेंट की अपनी प्रगति है।',
      'Aapka dukaan-daar delivery sambhalta hai. Neeche har shipment ki apni pragati hai.');
  String get preparingDelivery => _pick('Preparing your delivery',
      'आपकी डिलीवरी तैयार हो रही है', 'Aapki delivery taiyaar ho rahi hai');
  String vehicleLine(Object? a) =>
      _pick('Vehicle: $a', 'गाड़ी: $a', 'Gaadi: $a');
  String carrierLine(Object? a) =>
      _pick('Carrier: $a', 'ले जाने वाला: $a', 'Le jaane wala: $a');
  String trackingReferenceLine(Object? a) => _pick(
      'Tracking reference: $a', 'ट्रैकिंग नंबर: $a', 'Tracking number: $a');
  String get authorizedReplacementShipment => _pick(
      'Authorized replacement shipment',
      'मंज़ूर बदली शिपमेंट',
      'Manzoor badli shipment');
  String get materialsRejectedDeliveryRecorded => _pick(
      'All materials rejected. No delivery recorded.',
      'सभी सामान मना हो गया। कोई डिलीवरी दर्ज नहीं हुई।',
      'Sabhi samaan mana ho gaya. Koi delivery darj nahi hui.');
  String get replacementPartiallyRejected => _pick(
      'Replacement partially rejected.',
      'बदली कुछ मना हो गई।',
      'Badli kuch mana ho gayi.');
  String acceptedRejectedLine(Object? a, Object? b) => _pick(
      'Accepted: $a · Rejected: $b',
      'माना: $a · मना: $b',
      'Maana: $a · Mana: $b');
  String supportCaseLine(Object? a) =>
      _pick('Support case: $a', 'मदद केस: $a', 'Madad case: $a');
  String get awaitingExplicitSupportDispositionRefundReplacement => _pick(
      'Awaiting explicit Support disposition. No refund or replacement has been automatically issued.',
      'मदद के साफ फैसले का इंतज़ार है। कोई रिफंड या बदली अपने आप नहीं दी गई है।',
      'Madad ke saaf faisle ka intezaar hai. Koi refund ya badli apne aap nahi di gayi hai.');
  String get openShipmentSupportCase => _pick('Open shipment support case',
      'शिपमेंट मदद केस खोलें', 'Shipment madad case kholein');
  String get getDeliveryConfirmationCode => _pick(
      'Get delivery confirmation code',
      'डिलीवरी पुष्टि कोड लें',
      'Delivery pushti code lein');
  String get minutesIssue => _pick('5 minutes after issue',
      'जारी होने के 5 मिनट बाद', 'Jaari hone ke 5 minute baad');
  String get invoicesCreditNotes => _pick(
      'Invoices & credit notes', 'बिल और क्रेडिट नोट', 'Bill aur credit note');
  String get invoicesIssuedYet => _pick('No invoices issued yet',
      'अभी कोई बिल जारी नहीं हुआ', 'Abhi koi bill jaari nahi hua');
  String unitPriceLine(Object? a) =>
      _pick('Unit price: ₹$a', 'प्रति इकाई रेट: ₹$a', 'Prati ikai rate: ₹$a');
  String get returnRequests =>
      _pick('Return requests', 'वापसी मांगें', 'Wapsi maangein');
  String get returnsRequested => _pick(
      'No returns requested', 'कोई वापसी नहीं मांगी', 'Koi wapsi nahi maangi');
  String get returnApprovalRefundProcessingSeparateContact => _pick(
      'Return approval and refund processing are separate. Contact support for payment reconciliation.',
      'वापसी मंज़ूरी और रिफंड अलग हैं। पेमेंट मिलान के लिए मदद से संपर्क करें।',
      'Wapsi manzoori aur refund alag hain. Payment milaan ke liye madad se sampark karein.');
  String get selectMaterialsQuantitiesWantReviewedEligibility => _pick(
      'Select the materials and quantities you want reviewed. Eligibility is checked against delivered quantities.',
      'वह सामान और मात्रा चुनें जिसकी जांच चाहिए। योग्यता डिलीवर मात्रा से जांची जाती है।',
      'Wah samaan aur matra chunein jiski check chahiye. Yogyata deliver matra se check hoti hai.');
  String get reasonReturn =>
      _pick('Reason for return', 'वापसी का कारण', 'Wapsi ka kaaran');
  String get standardReturn =>
      _pick('Standard return', 'आम वापसी', 'Aam wapsi');
  String get damagedIncorrectMaterials => _pick(
      'Damaged or incorrect materials',
      'टूटा या गलत सामान',
      'Toota ya galat samaan');
  String returnQuantityLine(Object? a) =>
      _pick('Return quantity ($a)', 'वापसी मात्रा ($a)', 'Wapsi matra ($a)');
  String get attachPhotoPDF =>
      _pick('Attach photo or PDF', 'फोटो या PDF जोड़ें', 'Photo ya PDF jodein');
  String get photosPDFs =>
      _pick('Photos and PDFs', 'फोटो और PDF', 'Photo aur PDF');
  String get removeAttachment =>
      _pick('Remove attachment', 'जुड़ी फाइल हटाएं', 'Judi file hatayein');
  String get submitReturnRequest =>
      _pick('Submit return request', 'वापसी मांग भेजें', 'Wapsi maang bhejein');
  String get reviewSupplier2 => _pick('Review your supplier',
      'अपने दुकानदार को राय दें', 'Apne dukaan-daar ko raay dein');
  String get helpOthersBuildBetter => _pick(
      'Help others build better.',
      'दूसरों को बेहतर बनाने में मदद करें।',
      'Dusron ko behtar banane mein madad karein.');
  String get readyReview => _pick(
      'Ready to review', 'राय देने के लिए तैयार', 'Raay dene ke liye taiyaar');
  String reviewSubmittedLine(Object? a) => _pick(
      'Review submitted · $a', 'राय भेजी गई · $a', 'Raay bheji gayi · $a');
  String get newReviewsAvailable => _pick('No new reviews available',
      'कोई नई राय उपलब्ध नहीं', 'Koi nayi raay uplabdh nahi');
  String get experienceOptionalCharacters => _pick(
      'Your experience (optional, 8+ characters)',
      'आपका अनुभव (वैकल्पिक, 8+ अक्षर)',
      'Aapka anubhav (optional, 8+ akshar)');
  String get submitReview =>
      _pick('Submit review', 'राय भेजें', 'Raay bhejein');
  String get refundStatus =>
      _pick('Refund status', 'रिफंड स्थिति', 'Refund sthiti');
  String get refundsShownRecordedPaymentReconciliationWorkflow => _pick(
      'Refunds are shown when recorded by the payment and reconciliation workflow. Return approval does not mean a refund is complete.',
      'रिफंड पेमेंट और मिलान काम में दर्ज होने पर दिखते हैं। वापसी मंज़ूरी का मतलब रिफंड पूरा नहीं है।',
      'Refund payment aur milaan kaam mein darj hone par dikhte hain. Wapsi manzoori ka matlab refund poora nahi hai.');
  String get refundsRecorded => _pick(
      'No refunds recorded', 'कोई रिफंड दर्ज नहीं', 'Koi refund darj nahi');
  String get bankCreditAwaitingConfirmation => _pick(
      'Bank credit awaiting confirmation',
      'बैंक क्रेडिट पुष्टि का इंतज़ार है',
      'Bank credit pushti ka intezaar hai');
  String referenceLine(Object? a) =>
      _pick('Reference: $a', 'नंबर: $a', 'Number: $a');
  String processedPaymentProviderLine(Object? a) => _pick(
      'Processed by payment provider: $a',
      'पेमेंट देने वाले ने किया: $a',
      'Payment dene wale ne kiya: $a');
  String get pleaseAcceptTermsConditionsCreateAccount => _pick(
      'Please accept the Terms & Conditions to create an account.',
      'खाता बनाने के लिए कृपया नियम और शर्तें मानें।',
      'Khata banane ke liye kripya niyam aur shartein maanein.');
  String opensSecureLine(Object? a, Object? b) => _pick('$a. Opens secure $b',
      '$a। सुरक्षित $b खोलता है', '$a। Surakshit $b kholta hai');
  String get sign => _pick('sign-in', 'लॉगिन', 'login');
  String get createAccount2 =>
      _pick('Create Account', 'खाता बनाएं', 'Khata banayein');
  String get welcomeBack =>
      _pick('Welcome Back', 'वापस स्वागत है', 'Wapas swagat hai');
  String get signUpOrderBuildingMaterialsTrusted => _pick(
      'Sign up to order building materials from trusted suppliers.',
      'भरोसेमंद दुकानदारों से बिल्डिंग सामान ऑर्डर करने के लिए साइन अप करें।',
      'Bharosemand dukaan-daaron se building samaan order karne ke liye sign up karein.');
  String get loginContinueShoppingBuildingMaterials => _pick(
      'Login to continue shopping building materials.',
      'बिल्डिंग सामान खरीद जारी रखने के लिए लॉगिन करें।',
      'Building samaan kharid jaari rakhne ke liye login karein.');
  String get fullName => _pick('Full Name', 'पूरा नाम', 'Poora naam');
  String get mobileNumber2 =>
      _pick('Mobile Number', 'मोबाइल नंबर', 'Mobile number');
  String get email => _pick('Email', 'ईमेल', 'Email pata');
  String get mobileNumberEmail => _pick('Mobile Number or Email',
      'मोबाइल नंबर या ईमेल', 'Mobile number ya email');
  String get password => _pick('Password', 'पासवर्ड', 'Password daalein');
  String get confirmPassword =>
      _pick('Confirm Password', 'पासवर्ड फिर लिखें', 'Password phir likhein');
  String get agree => _pick('I agree to the ', 'सहमत हूं: ', 'Sahmat hoon: ');
  String get termsConditions =>
      _pick('Terms & Conditions', 'नियम और शर्तें', 'Niyam aur shartein');
  String get privacyPolicy2 =>
      _pick('Privacy Policy', 'गोपनीयता नीति', 'Gopniyata neeti');
  String get forgotPassword =>
      _pick('Forgot Password?', 'पासवर्ड भूल गए?', 'Password bhool gaye?');
  String get signUp => _pick('Sign Up', 'साइन अप', 'Sign up');
  String get login => _pick('Login', 'लॉगिन', 'Login karein');
  String get orContinueWith =>
      _pick('or continue with', 'या इससे जारी रखें', 'ya isse jaari rakhein');
  String get alreadyAccount => _pick(
      'Already have an account? ', 'पहले से खाता है? ', 'Pehle se khata hai? ');
  String get donTAccount =>
      _pick('Don’t have an account? ', 'खाता नहीं है? ', 'Khata nahi hai? ');
  String get credentialsVerificationHandledSecureClerkSign => _pick(
      'Credentials and verification are handled by secure Clerk sign-in.',
      'जानकारी और जांच सुरक्षित Clerk लॉगिन से होती है।',
      'Jaankari aur check surakshit Clerk login se hoti hai.');
  String get readFullAnnouncement => _pick(
      'Read full announcement', 'पूरी घोषणा पढ़ें', 'Poori ghoshna padhein');
  String get site => _pick('Your site', 'आपकी साइट', 'Aapki site');
  String get couldLoadCategories => _pick('Could not load categories.',
      'प्रकार लोड नहीं हुए।', 'Prakaar load nahi hue.');
  String get nearbySuppliers =>
      _pick('Nearby Suppliers', 'पास के दुकानदार', 'Paas ke dukaan-daar');
  String get chooseDeliveryAddressSeeNearbySuppliers => _pick(
      'Choose your delivery address to see nearby suppliers.',
      'पास के दुकानदार देखने के लिए अपना डिलीवरी पता चुनें।',
      'Paas ke dukaan-daar dekhne ke liye apna delivery pata chunein.');
  String get couldLoadNearbySuppliers => _pick(
      'Could not load nearby suppliers.',
      'पास के दुकानदार लोड नहीं हुए।',
      'Paas ke dukaan-daar load nahi hue.');
  String get suppliersDeliverAddressYet => _pick(
      'No suppliers deliver to this address yet.',
      'अभी कोई दुकानदार इस पते पर डिलीवरी नहीं करता।',
      'Abhi koi dukaan-daar is pate par delivery nahi karta.');
  String get dealDay => _pick('Deal of the Day', 'आज की डील', 'Aaj ki deal');
  String get featuredProducts =>
      _pick('Featured Products', 'खास प्रोडक्ट', 'Khaas product');
  String get bestSellingProducts => _pick('Best Selling Products',
      'सबसे ज़्यादा बिकने वाले प्रोडक्ट', 'Sabse zyada bikne wale product');
  String get couldLoadMaterials => _pick('Could not load materials.',
      'सामान लोड नहीं हुआ।', 'Samaan load nahi hua.');
  String get productsLivePricesAppearHere => _pick(
      'Products and live prices will appear here.',
      'प्रोडक्ट और चालू रेट यहां दिखेंगे।',
      'Product aur chalu rate yahan dikhenge.');
  String get tryAgain =>
      _pick('Try again', 'फिर कोशिश करें', 'Phir try karein');
  String get viewPrice => _pick('View price', 'रेट देखें', 'Rate dekhein');
  String get view => _pick('View', 'देखें', 'Dekhein');
  String get returnTermsWereRecordedItemContact => _pick(
      'Return terms were not recorded for this item. Contact support for help.',
      'इस आइटम के वापसी नियम दर्ज नहीं थे। मदद के लिए मदद टीम से संपर्क करें।',
      'Is item ke wapsi niyam darj nahi the. Madad ke liye madad team se sampark karein.');
  String get returnTermsConfirmedContactSupportBuying => _pick(
      'Return terms are not confirmed. Contact support before buying.',
      'वापसी नियम पक्के नहीं हैं। खरीदने से पहले मदद टीम से संपर्क करें।',
      'Wapsi niyam pakke nahi hain. Kharidne se pehle madad team se sampark karein.');
  String get returnTermsPurchase => _pick('Return terms at purchase',
      'खरीद के समय वापसी नियम', 'Kharid ke samay wapsi niyam');
  String get returnExchangeTerms => _pick('Return and exchange terms',
      'वापसी और बदलने के नियम', 'Wapsi aur badalne ke niyam');
  String get returnsAllowedSubjectConditionsBelow => _pick(
      'Returns allowed subject to the conditions below',
      'नीचे शर्तों के साथ वापसी मंज़ूर है',
      'Neeche sharton ke saath wapsi manzoor hai');
  String get standardReturnsAllowedUnderTheseTerms => _pick(
      'Standard returns not allowed under these terms',
      'इन नियमों में आम वापसी मंज़ूर नहीं',
      'In niyamon mein aam wapsi manzoor nahi');
  String get exchangeAvailableSubjectConditions => _pick(
      'Exchange available subject to conditions',
      'शर्तों के साथ बदलना उपलब्ध है',
      'Sharton ke saath badalna uplabdh hai');
  String get standardExchangeOffered => _pick('Standard exchange not offered',
      'आम बदलना नहीं दिया जाता', 'Aam badalna nahi diya jata');
  String windowDaysLine(Object? a) =>
      _pick('Window: $a days', 'समय: $a दिन', 'Samay: $a din');
  String get conditions => _pick('Conditions', 'शर्तें', 'Shartein');
  String get exclusions =>
      _pick('Exclusions', 'छूट वाले मामले', 'Chhoot wale maamle');
  String get howGetHelp =>
      _pick('How to get help', 'मदद कैसे लें', 'Madad kaise lein');
  String get contactSupportDamagedIncorrectMaterials => _pick(
      'Contact support for damaged or incorrect materials.',
      'टूटे या गलत सामान के लिए मदद टीम से संपर्क करें।',
      'Toote ya galat samaan ke liye madad team se sampark karein.');
  String get checkingReturnTerms => _pick('Checking return terms…',
      'वापसी नियम जांच रहे हैं…', 'Wapsi niyam check kar rahe hain…');
  String get couldLoadReturnTermsTryAgain => _pick(
      'Could not load return terms. Try again',
      'वापसी नियम लोड नहीं हुए। फिर कोशिश करें',
      'Wapsi niyam load nahi hue. Phir try karein');
  String get bulkQuotations =>
      _pick('Bulk quotations', 'बड़े कोटेशन', 'Bade quotation');
  String get bigPlansBetterSourcing => _pick('Big plans.\nBetter sourcing.',
      'बड़ी योजना।\nबेहतर सामान।', 'Badi yojna.\nBehtar samaan.');
  String get compareMaterialPricesFreightDeliveryTerms => _pick(
      'Compare material prices, freight and delivery terms from invited suppliers.',
      'बुलाए दुकानदारों से सामान रेट, भाड़ा और डिलीवरी नियम मिलाएं।',
      'Bulaye dukaan-daaron se samaan rate, bhaada aur delivery niyam milayein.');
  String get requestQuotation =>
      _pick('Request a quotation', 'कोटेशन मांगें', 'Quotation maangein');
  String get requests =>
      _pick('Your requests', 'आपकी मांगें', 'Aapki maangein');
  String materialsLine(Object? a, Object? b) =>
      _pick('$a materials · $b', '$a सामान · $b', '$a samaan · $b');
  String get chooseSellingUnit =>
      _pick('Choose a selling unit', 'बिक्री इकाई चुनें', 'Bikri ikai chunein');
  String get tellWhatReBuilding => _pick('Tell us what you’re building.',
      'बताइए आप क्या बना रहे हैं।', 'Bataiye aap kya bana rahe hain.');
  String get chooseMaterialsDeliverySiteInviteSuppliers => _pick(
      'Choose materials and a delivery site, then invite suppliers to quote.',
      'सामान और डिलीवरी जगह चुनें, फिर दुकानदारों को रेट देने बुलाएं।',
      'Samaan aur delivery jagah chunein, phir dukaan-daaron ko rate dene bulayein.');
  String get removeMaterial =>
      _pick('Remove material', 'सामान हटाएं', 'Samaan hatayein');
  String get addMaterial =>
      _pick('Add material', 'सामान जोड़ें', 'Samaan jodein');
  String get deliverySite =>
      _pick('Delivery site', 'डिलीवरी जगह', 'Delivery jagah');
  String get addDeliveryAddressProfileFirst => _pick(
      'Add a delivery address from your profile first.',
      'पहले अपनी प्रोफ़ाइल से डिलीवरी पता जोड़ें।',
      'Pehle apni profile se delivery pata jodein.');
  String get inviteSuppliers =>
      _pick('Invite suppliers', 'दुकानदार बुलाएं', 'Dukaan-daar bulayein');
  String get supplierChoicesAppearAddingMaterial => _pick(
      'Supplier choices appear after adding a material.',
      'सामान जोड़ने के बाद दुकानदार विकल्प दिखते हैं।',
      'Samaan jodne ke baad dukaan-daar vikalp dikhte hain.');
  String referenceLine2(Object? a) =>
      _pick('Reference $a', 'नंबर $a', 'Number $a');
  String get materialDeliveryNotesOptional => _pick(
      'Material and delivery notes (optional)',
      'सामान और डिलीवरी नोट (वैकल्पिक)',
      'Samaan aur delivery note (optional)');
  String get sendSuppliers => _pick(
      'Send to suppliers', 'दुकानदारों को भेजें', 'Dukaan-daaron ko bhejein');
  String get finishSendingRequest => _pick('Finish sending request',
      'मांग भेजना पूरा करें', 'Maang bhejna poora karein');
  String get requestRetainedSafeRetryConnectionInterruption => _pick(
      'This request is retained for safe retry after a connection interruption.',
      'कनेक्शन रुकने के बाद सुरक्षित फिर कोशिश के लिए यह मांग रखी गई है।',
      'Connection rukne ke baad surakshit phir try ke liye ye maang rakhi gayi hai.');
  String get chooseMaterial =>
      _pick('Choose a material', 'सामान चुनें', 'Samaan chunein');
  String get searchMaterials2 =>
      _pick('Search materials', 'सामान खोजें', 'Samaan khojein');
  String get materialsFound => _pick(
      'No materials found', 'कोई सामान नहीं मिला', 'Koi samaan nahi mila');
  String get quotationRequest =>
      _pick('Quotation request', 'कोटेशन मांग', 'Quotation maang');
  String get requestedMaterials =>
      _pick('Requested materials', 'मांगा सामान', 'Maanga samaan');
  String get supplierQuotations =>
      _pick('Supplier quotations', 'दुकानदार कोटेशन', 'Dukaan-daar quotation');
  String get waitingSupplierQuotations => _pick(
      'Waiting for supplier quotations',
      'दुकानदार कोटेशन का इंतज़ार है',
      'Dukaan-daar quotation ka intezaar hai');
  String validUntilLine(Object? a) =>
      _pick('Valid until $a', '$a तक मान्य', '$a tak maanya');
  String get provisionalQuotationSupplierMustLinkApproved => _pick(
      'Provisional quotation: the supplier must link an approved stocked offer for every material before checkout.',
      'अस्थायी कोटेशन: चेकआउट से पहले दुकानदार को हर सामान के लिए मंज़ूर स्टॉक वाला रेट जोड़ना होगा।',
      'Asthayi quotation: checkout se pehle dukaan-daar ko har samaan ke liye manzoor stock wala rate jodna hoga.');
  String get acceptQuotation =>
      _pick('Accept this quotation', 'यह कोटेशन मानें', 'Ye quotation maanein');
  String get updateRequestedWaitSupplierSRevised => _pick(
      'Update requested. Wait for the supplier’s revised quotation.',
      'बदलाव मांगा गया। दुकानदार के बदले कोटेशन का इंतज़ार करें।',
      'Badlav manga gaya. Dukaan-daar ke badle quotation ka intezaar karein.');
  String get askSupplierUpdateQuote => _pick(
      'Ask supplier to update quote',
      'दुकानदार से कोटेशन बदलने को कहें',
      'Dukaan-daar se quotation badalne ko kahein');
  String get requestStockedRevision2 => _pick('Request stocked revision',
      'स्टॉक वाला बदलाव मांगें', 'Stock wala badlav maangein');
  String get continueCheckout2 => _pick('Continue to checkout',
      'चेकआउट पर आगे बढ़ें', 'Checkout par aage badhein');
  String get cancelRequest =>
      _pick('Cancel request', 'मांग रद्द करें', 'Maang cancel karein');
  String get cannotFindMaterialNeedTellTeam => _pick(
      'Cannot find the material you need? Tell our team.',
      'चाहिए सामान नहीं मिला? हमारी टीम को बताइए।',
      'Chahiye samaan nahi mila? Hamari team ko bataiye.');
  String get materialName =>
      _pick('Material name *', 'सामान का नाम *', 'Samaan ka naam *');
  String get includePhoneNumbersAddressesPrivateContact => _pick(
      'Do not include phone numbers, addresses or private contact details.',
      'फोन नंबर, पता या निजी संपर्क जानकारी न डालें।',
      'Phone number, pata ya niji sampark jaankari na daalein.');
  String get sendSuggestion =>
      _pick('Send suggestion', 'सुझाव भेजें', 'Sujhav bhejein');
  String get retrySameSuggestion => _pick('Retry same suggestion',
      'वही सुझाव फिर भेजें', 'Wahi sujhav phir bhejein');
  String get suggestionsYet =>
      _pick('No suggestions yet', 'अभी कोई सुझाव नहीं', 'Abhi koi sujhav nahi');
  String get earlierSuggestions =>
      _pick('Earlier suggestions', 'पहले के सुझाव', 'Pehle ke sujhav');
  String get latestSuggestions =>
      _pick('Latest suggestions', 'नए सुझाव', 'Naye sujhav');
  String get productSuggestion =>
      _pick('Product suggestion', 'प्रोडक्ट सुझाव', 'Product sujhav');
  String suggestionOriginCustomer(String? name) => name == null || name.isEmpty
      ? _pick('Requested by you (customer)', 'आपने मांगा (ग्राहक)',
          'Aapne manga (customer)')
      : _pick('Requested by customer: $name', 'ग्राहक ने मांगा: $name',
          'Customer ne manga: $name');
  String get suggestionHistoryTruncated => _pick(
        'Older updates exist beyond this list.',
        'इस सूची के बाद पुराने अपडेट भी हैं।',
        'Is list ke baad purane update bhi hain.',
      );
  String get productPhotosTruncated => _pick(
        'More photos exist beyond the ones shown.',
        'दिखाई गई फोटो के अलावा और फोटो भी हैं।',
        'Dikhayi gayi photo ke alawa aur photo bhi hain.',
      );
  String get reference => _pick('Reference', 'नंबर', 'Number');
  String get brand => _pick('Brand', 'ब्रांड', 'Brand ka naam');
  String get size => _pick('Size', 'आकार', 'Size (aakaar)');
  String get notes => _pick('Notes', 'नोट', 'Note');
  String get viewMaterial =>
      _pick('View material', 'सामान देखें', 'Samaan dekhein');
  String get updates => _pick('Updates', 'अपडेट', 'Update');
  String get builtAround =>
      _pick('Built around you.', 'आपके आसपास बनाया।', 'Aapke aaspaas banaya.');
  String get account => _pick('Your account', 'आपका खाता', 'Aapka khata');
  String get welcomeSplyzo => _pick(
      'Welcome to Splyzo', 'Splyzo में स्वागत है', 'Splyzo mein swagat hai');
  String get materialsProjects => _pick('Your materials. Your projects.',
      'आपका सामान। आपके प्रोजेक्ट।', 'Aapka samaan. Aapke project.');
  String get betterWayBuild => _pick('A better way to build.',
      'बनाने का बेहतर तरीका।', 'Banane ka behtar tareeka.');
  String get workspace => _pick('Your workspace', 'आपकी जगह', 'Aapki jagah');
  String get hereHelp =>
      _pick('Here to help', 'मदद के लिए यहां', 'Madad ke liye yahan');
  String get privacyPolicy3 =>
      _pick('Privacy policy', 'गोपनीयता नीति', 'Gopniyata neeti');
  String get splyzoMATERIALSWHATSNEXT => _pick(
      'SPLYZO · MATERIALS FOR WHAT’S NEXT',
      'SPLYZO · अगले काम के लिए सामान',
      'SPLYZO · Agale kaam ke liye samaan');
  String get deliveryAddresses =>
      _pick('Delivery addresses', 'डिलीवरी पते', 'Delivery pate');
  String get deliverRightPlace => _pick('Deliver to the right place.',
      'सही जगह डिलीवरी करें।', 'Sahi jagah delivery karein.');
  String get whereBuilding => _pick('Where are you building?',
      'आप कहां बना रहे हैं?', 'Aap kahan bana rahe hain?');
  String get selected => _pick('Selected', 'चुना हुआ', 'Chuna hua');
  String get deliverHere =>
      _pick('Deliver here', 'यहां डिलीवरी करें', 'Yahan delivery karein');
  String get edit => _pick('Edit', 'बदलें', 'Badlein');
  String get deleteAddress =>
      _pick('Delete address', 'पता हटाएं', 'Pata hatayein');
  String get addDeliveryAddress2 => _pick(
      'Add a delivery address', 'डिलीवरी पता जोड़ें', 'Delivery pata jodein');
  String get newDeliveryAddress =>
      _pick('New delivery address', 'नया डिलीवरी पता', 'Naya delivery pata');
  String get editAddress => _pick('Edit address', 'पता बदलें', 'Pata badlein');
  String get whereShouldDeliver => _pick('Where should we deliver?',
      'हम कहां डिलीवरी करें?', 'Hum kahan delivery karein?');
  String get addSiteAddressContactDelivery => _pick(
      'Add the site address and a contact for the delivery.',
      'साइट पता और डिलीवरी संपर्क जोड़ें।',
      'Site pata aur delivery sampark jodein.');
  String get deliveryAvailableCityYetPleaseContact => _pick(
      'Delivery is not available in any city yet. Please contact support.',
      'अभी किसी शहर में डिलीवरी उपलब्ध नहीं है। कृपया मदद टीम से संपर्क करें।',
      'Abhi kisi sheher mein delivery uplabdh nahi hai. Kripya madad team se sampark karein.');
  String get landmarkOptional => _pick('Landmark (optional)',
      'पहचान जगह (वैकल्पिक)', 'Pahchan jagah (optional)');
  String get addressLabel => _pick('Address label', 'पता नाम', 'Pata naam');
  String get eGNewHome =>
      _pick('e.g. New home', 'जैसे नया घर', 'Jaise naya ghar');
  String get defaultDeliveryAddress => _pick(
      'Default delivery address', 'मुख्य डिलीवरी पता', 'Mukhya delivery pata');
  String get saveAddress =>
      _pick('Save address', 'पता सेव करें', 'Pata save karein');
  String get saveLittleInspiration => _pick('Save a little inspiration',
      'थोड़ी प्रेरणा सेव करें', 'Thodi prerna save karein');
  String get reviewLatestSupplierOffers => _pick(
      'Review latest supplier offers',
      'नए दुकानदार रेट जांचें',
      'Naye dukaan-daar rate check karein');
  String get checkAvailability =>
      _pick('Check availability', 'उपलब्धता जांचें', 'Uplabdhata check karein');
  String get removeSavedOffer =>
      _pick('Remove saved offer', 'सेव रेट हटाएं', 'Save rate hatayein');
  String get letSSortOut => _pick(
      'Let’s sort it out.', 'चलिए ठीक करते हैं।', 'Chaliye theek karte hain.');
  String get sendMessageSupportTeamKeepEvery => _pick(
      'Send a message to our support team and keep every update together.',
      'हमारी मदद टीम को संदेश भेजें और हर अपडेट साथ रखें।',
      'Hamari madad team ko message bhejein aur har update saath rakhein.');
  String get createSupportRequest => _pick(
      'Create a support request', 'मदद मांग बनाएं', 'Madad maang banayein');
  String get conversations =>
      _pick('Your conversations', 'आपकी बातचीत', 'Aapki baatcheet');
  String get supportRequests =>
      _pick('No support requests', 'कोई मदद मांग नहीं', 'Koi madad maang nahi');
  String get newSupportRequest =>
      _pick('New support request', 'नई मदद मांग', 'Nayi madad maang');
  String get sendRequest =>
      _pick('Send request', 'मांग भेजें', 'Maang bhejein');
  String get supportConversation =>
      _pick('Support conversation', 'मदद बातचीत', 'Madad baatcheet');
  String get loadingEarlierMessages => _pick('Loading earlier messages…',
      'पुराने संदेश लोड हो रहे हैं…', 'Purane message load ho rahe hain…');
  String get loadEarlierMessages => _pick('Load earlier messages',
      'पुराने संदेश लोड करें', 'Purane message load karein');
  String get sendReply => _pick('Send reply', 'जवाब भेजें', 'Jawab bhejein');
  String get policyUnavailable =>
      _pick('Policy unavailable', 'नीति उपलब्ध नहीं', 'Neeti uplabdh nahi');
  String get projectsSites2 =>
      _pick('Projects & sites', 'प्रोजेक्ट और साइट', 'Project aur site');
  String get deliveryAddressUnavailableRelinkAddressCheckout => _pick(
      'Delivery address unavailable. Relink an address before checkout.',
      'डिलीवरी पता उपलब्ध नहीं। चेकआउट से पहले पता फिर जोड़ें।',
      'Delivery pata uplabdh nahi. Checkout se pehle pata phir jodein.');
  String get availableCheckout => _pick('Not available at checkout',
      'चेकआउट पर उपलब्ध नहीं', 'Checkout par uplabdh nahi');
  String get addressNeedsAttention => _pick('Address needs attention',
      'पते पर ध्यान चाहिए', 'Pate par dhyaan chahiye');
  String get projectActive => _pick(
      'Project not active', 'प्रोजेक्ट चालू नहीं है', 'Project chalu nahi hai');
  String get availableCheckout2 => _pick(
      'Available at checkout', 'चेकआउट पर उपलब्ध', 'Checkout par uplabdh');
  String get relinkAddress =>
      _pick('Relink address', 'पता फिर जोड़ें', 'Pata phir jodein');
  String get editSite => _pick('Edit site', 'साइट बदलें', 'Site badlein');
  String get deactivateSite =>
      _pick('Deactivate site', 'साइट बंद करें', 'Site band karein');
  String get everySiteOrganised => _pick('Every site, organised.',
      'हर साइट, संभली हुई।', 'Har site, sambhali hui.');
  String get groupConstructionSitesUnderProjectLink => _pick(
      'Group your construction sites under a project, then link material orders to the right delivery location at checkout.',
      'अपनी निर्माण साइट प्रोजेक्ट में रखें, फिर चेकआउट पर सामान ऑर्डर सही डिलीवरी जगह से जोड़ें।',
      'Apni nirmaan site project mein rakhein, phir checkout par samaan order sahi delivery jagah se jodein.');
  String activeProjectsLine(Object? a) =>
      _pick('$a active projects', '$a चालू प्रोजेक्ट', '$a chalu project');
  String activeSitesLine(Object? a) =>
      _pick('$a active sites', '$a चालू साइट', '$a chalu site');
  String get createProject =>
      _pick('Create a project', 'प्रोजेक्ट बनाएं', 'Project banayein');
  String get nameProjectAddDeliverySiteSelect => _pick(
      '1. Name your project.  2. Add a delivery site.  3. Select the site at checkout. Projects and sites are optional.',
      '1. प्रोजेक्ट नाम दें।  2. डिलीवरी साइट जोड़ें।  3. चेकआउट पर साइट चुनें। प्रोजेक्ट और साइट वैकल्पिक हैं।',
      '1. Project naam dein.  2. Delivery site jodein.  3. Checkout par site chunein. Project aur site optional hain.');
  String get projects =>
      _pick('Your projects', 'आपके प्रोजेक्ट', 'Aapke project');
  String get startFirstProject => _pick('Start your first project',
      'अपना पहला प्रोजेक्ट शुरू करें', 'Apna pehla project shuru karein');
  String get addSite => _pick('Add site', 'साइट जोड़ें', 'Site jodein');
  String get editProject =>
      _pick('Edit project', 'प्रोजेक्ट बदलें', 'Project badlein');
  String get archiveProject => _pick(
      'Archive project', 'प्रोजेक्ट पुराना करें', 'Project purana karein');
  String get independentSites =>
      _pick('Independent sites', 'अलग साइट', 'Alag site');
  String get sitesWithoutProjectAppearHereShop => _pick(
      'Sites without a project appear here. You can shop without creating a project.',
      'बिना प्रोजेक्ट वाली साइट यहां दिखती है। आप बिना प्रोजेक्ट बनाए खरीद सकते हैं।',
      'Bina project wali site yahan dikhti hai. Aap bina project banaye kharid sakte hain.');
  String get addConstructionSite => _pick(
      'Add a construction site', 'निर्माण साइट जोड़ें', 'Nirmaan site jodein');
  String get newProject =>
      _pick('New project', 'नया प्रोजेक्ट', 'Naya project');
  String get startName =>
      _pick('Start with a name', 'नाम से शुरू करें', 'Naam se shuru karein');
  String get manageProject => _pick('Manage your project',
      'अपना प्रोजेक्ट संभालें', 'Apna project sambhalein');
  String get keepRelatedDeliveryLocationsTogetherPrevious => _pick(
      'Keep related delivery locations together. Your previous orders are not changed.',
      'जुड़ी डिलीवरी जगह साथ रखें। आपके पिछले ऑर्डर नहीं बदलते।',
      'Judi delivery jagah saath rakhein. Aapke pichhle order nahi badalte.');
  String get eGHomeRenovation =>
      _pick('e.g. Home renovation', 'जैसे घर मरम्मत', 'Jaise ghar marammat');
  String get referenceOptional =>
      _pick('Reference (optional)', 'नंबर (वैकल्पिक)', 'Number (optional)');
  String get projectStatus =>
      _pick('Project status', 'प्रोजेक्ट स्थिति', 'Project sthiti');
  String get saveProject =>
      _pick('Save project', 'प्रोजेक्ट सेव करें', 'Project save karein');
  String get newConstructionSite =>
      _pick('New construction site', 'नई निर्माण साइट', 'Nayi nirmaan site');
  String get editConstructionSite => _pick(
      'Edit construction site', 'निर्माण साइट बदलें', 'Nirmaan site badlein');
  String get setUpDeliveryLocation => _pick('Set up a delivery location',
      'डिलीवरी जगह बनाएं', 'Delivery jagah banayein');
  String get chooseSavedAddressOptionallyGroupSite => _pick(
      'Choose a saved address and optionally group the site under a project.',
      'सेव पता चुनें और चाहें तो साइट प्रोजेक्ट में रखें।',
      'Save pata chunein aur chahein to site project mein rakhein.');
  String get eGMainHouseBlock => _pick('e.g. Main house or Block A',
      'जैसे मुख्य घर या ब्लॉक A', 'Jaise mukhya ghar ya Block A');
  String get chooseAvailableDeliveryAddress => _pick(
      'Choose an available delivery address.',
      'उपलब्ध डिलीवरी पता चुनें।',
      'Uplabdh delivery pata chunein.');
  String get manageDeliveryAddresses => _pick('Manage delivery addresses',
      'डिलीवरी पते संभालें', 'Delivery pate sambhalein');
  String get projectOptional => _pick(
      'Project (optional)', 'प्रोजेक्ट (वैकल्पिक)', 'Project (optional hai)');
  String get project =>
      _pick('No project', 'कोई प्रोजेक्ट नहीं', 'Koi project nahi');
  String get linkedProjectActiveChooseActiveProject => _pick(
      'The linked project is not active. Choose an active project or explicitly select No project.',
      'जुड़ा प्रोजेक्ट चालू नहीं है। चालू प्रोजेक्ट चुनें या साफ तौर पर कोई प्रोजेक्ट नहीं चुनें।',
      'Juda project chalu nahi hai. Chalu project chunein ya saaf taur par koi project nahi chunein.');
  String get vehicleAccessUnloadingNotesOptional => _pick(
      'Vehicle access / unloading notes (optional)',
      'गाड़ी पहुंच / उतारने नोट (वैकल्पिक)',
      'Gaadi pahunch / utaarne note (optional)');
  String get activeSite => _pick('Active site', 'चालू साइट', 'Chalu site');
  String get allowSelectionCheckoutEligible => _pick(
      'Allow selection at checkout when eligible.',
      'योग्य होने पर चेकआउट पर चुनने दें।',
      'Yogya hone par checkout par chunne dein.');
  String get saveSite =>
      _pick('Save site', 'साइट सेव करें', 'Site save karein');
  String get whereDeliverChargesOpeningHours => _pick(
      'Where you deliver, charges and opening hours',
      'आप कहां डिलीवरी करते हैं, चार्ज और खुलने का समय',
      'Aap kahan delivery karte hain, charge aur khulne ka samay');
  String get returnedMaterialsCustomerFeedback => _pick(
      'Returned materials and customer feedback',
      'वापस सामान और ग्राहक राय',
      'Wapas samaan aur customer raay');
  String get paymentsCashCollectionInvoices => _pick(
      'Payments, cash collection and invoices',
      'पेमेंट, कैश जमा और बिल',
      'Payment, cash jama aur bill');
  String get supplierApplications => _pick(
      'Supplier applications', 'दुकानदार अर्ज़ियां', 'Dukaan-daar arziyaan');
  String get manageBusinessRegistrationDocuments => _pick(
      'Manage business registration and documents',
      'व्यापार रजिस्ट्रेशन और कागज़ संभालें',
      'Vyapaar registration aur kagaz sambhalein');
  String get signOutAccount => _pick('Sign out of this account',
      'इस खाते से लॉग आउट करें', 'Is khate se log out karein');
  String get returnsReviewsCouldVerifiedOldData => _pick(
      'Returns and reviews could not be verified. Old data is hidden.',
      'वापसी और राय जांची नहीं जा सकी। पुरानी जानकारी छिपा दी गई है।',
      'Wapsi aur raay check nahi ho saki. Purani jaankari chhupa di gayi hai.');
  String get totalReceived => _pick('Total received', 'कुल मिला', 'Kul mila');
  String get conditionMissingGoods => _pick(
      'Condition / missing goods', 'हालत / कम सामान', 'Haalat / kam samaan');
  String get returnCurrentlyApprovedReceiptRefreshReview => _pick(
      'Return is not currently approved for receipt. Refresh to review.',
      'वापसी अभी लेने के लिए मंज़ूर नहीं है। जांच के लिए फिर देखें।',
      'Wapsi abhi lene ke liye manzoor nahi hai. Check ke liye phir dekhein.');
  String get supplierCareUnavailable => _pick('Supplier care unavailable',
      'दुकानदार देखभाल उपलब्ध नहीं', 'Dukaan-daar dekhbhal uplabdh nahi');
  String get recheckSupplierAccess => _pick('Recheck supplier access',
      'दुकानदार एक्सेस फिर जांचें', 'Dukaan-daar access phir check karein');
  String get returnsReviews2 =>
      _pick('Returns & reviews', 'वापसी और राय', 'Wapsi aur raay');
  String get returnsRefunds =>
      _pick('Returns and refunds', 'वापसी और रिफंड', 'Wapsi aur refund');
  String get splyzoApprovesReturnsReceivingGoodsAutomatically => _pick(
      'Splyzo approves returns. Receiving goods does not automatically refund customers or add stock.',
      'Splyzo वापसी मंज़ूर करता है। सामान लेने से ग्राहक को अपने आप रिफंड या स्टॉक नहीं जुड़ता।',
      'Splyzo wapsi manzoor karta hai. Samaan lene se customer ko apne aap refund ya stock nahi judta.');
  String get returnClaims =>
      _pick('Return claims', 'वापसी दावे', 'Wapsi daave');
  String get customerReviews =>
      _pick('Customer reviews', 'ग्राहक राय', 'Customer raay');
  String get chooseOrderSeeReturnRequests => _pick(
      'Choose an order to see its return requests.',
      'वापसी मांग देखने के लिए ऑर्डर चुनें।',
      'Wapsi maang dekhne ke liye order chunein.');
  String get supplierOrders => _pick('No supplier orders',
      'कोई दुकानदार ऑर्डर नहीं', 'Koi dukaan-daar order nahi');
  String get returnsBecomeVisibleAgainstCustomerOrder => _pick(
      'Returns become visible against a customer order.',
      'वापसी ग्राहक ऑर्डर के साथ दिखती है।',
      'Wapsi customer order ke saath dikhti hai.');
  String get supplierOrder =>
      _pick('Supplier order', 'दुकानदार ऑर्डर', 'Dukaan-daar order');
  String orderLine(Object? a, Object? b) =>
      _pick('Order $a · $b', 'ऑर्डर $a · $b', 'Aapka order $a · $b');
  String get returnClaimsOrder => _pick(
      'No return claims for this order',
      'इस ऑर्डर के लिए कोई वापसी दावा नहीं',
      'Is order ke liye koi wapsi daava nahi');
  String get viewContainsServerVerifiedSupplierOwned => _pick(
      'This view contains only server-verified, supplier-owned claims.',
      'इस दृश्य में सिर्फ सर्वर-जांचे, दुकानदार के दावे हैं।',
      'Is drishya mein sirf server-check kiye, dukaan-daar ke daave hain.');
  String returnLine(Object? a) => _pick('Return $a', 'वापसी $a', 'Wapsi $a');
  String requestedReceivedItemLine(
          Object? a, Object? b, Object? c, Object? d) =>
      _pick(
          '$a requested · $b received · $c · item $d',
          '$a मांगा · $b मिला · $c · आइटम $d',
          '$a maanga · $b mila · $c · item $d');
  String get verified2 =>
      _pick('not verified', 'जांचा नहीं गया', 'check nahi hua');
  String supportNoteLine(Object? a) =>
      _pick('Support note: $a', 'मदद नोट: $a', 'Madad note: $a');
  String privateEvidenceItemsFileLine(Object? a) => _pick(
      '$a private evidence items on file',
      'फाइल पर $a निजी सबूत आइटम',
      'File par $a niji saboot item');
  String get financeREFUNDED => _pick('Finance: NOT REFUNDED',
      'पेमेंट: रिफंड नहीं हुआ', 'Payment: refund nahi hua');
  String get confirmGoodsReceived => _pick('Confirm goods received',
      'सामान मिलना पक्का करें', 'Samaan milna pakka karein');
  String get customerFeedback =>
      _pick('Customer feedback', 'ग्राहक राय', 'Customer raay');
  String get splyzoSupportReviewsCustomerFeedback => _pick(
      'Splyzo support reviews customer feedback.',
      'Splyzo मदद टीम ग्राहक राय जांचती है।',
      'Splyzo madad team customer raay check karti hai.');
  String get customerReviewsYet => _pick('No customer reviews yet',
      'अभी कोई ग्राहक राय नहीं', 'Abhi koi customer raay nahi');
  String get verifiedSupplierFeedbackAppearHere => _pick(
      'Verified supplier feedback will appear here.',
      'जांची दुकानदार राय यहां दिखेगी।',
      'Check ki dukaan-daar raay yahan dikhegi.');
  String starsLine(Object? a) =>
      _pick('$a / 5 stars', '$a / 5 सितारे', '$a / 5 sitaare');
  String orderLine2(Object? a) =>
      _pick('Order $a', 'ऑर्डर $a', 'Aapka order $a');
  String get searchOptions =>
      _pick('Search options', 'विकल्प खोजें', 'Vikalp khojein');
  String get optionsAvailableRefreshCatalog => _pick(
      'No options are available. Refresh the catalog.',
      'कोई विकल्प उपलब्ध नहीं है। कैटलॉग फिर देखें।',
      'Koi vikalp uplabdh nahi hai. Catalog phir dekhein.');
  String get matchesTryAnotherName => _pick(
      'No matches. Try another name.',
      'कोई मिलान नहीं। दूसरा नाम आज़माएं।',
      'Koi milaan nahi. Dusra naam aazmayein.');
  String get listingDetails =>
      _pick('Listing details', 'लिस्टिंग जानकारी', 'Listing jaankari');
  String get productPriceCustomersSee => _pick(
      'Your product and the price customers see.',
      'आपका प्रोडक्ट और ग्राहक को दिखने वाला रेट।',
      'Aapka product aur customer ko dikhne wala rate.');
  String get editProduct =>
      _pick('Edit product', 'प्रोडक्ट बदलें', 'Product badlein');
  String get bulkDiscounts =>
      _pick('Bulk discounts', 'ज़्यादा मात्रा छूट', 'Zyada matra chhoot');
  String get offerLowerPriceCustomersBuyMore => _pick(
      'Offer a lower price when customers buy more.',
      'ग्राहक ज़्यादा खरीदे तो कम रेट दें।',
      'Customer zyada kharide to kam rate dein.');
  String get bulkDiscountsYet => _pick('No bulk discounts yet',
      'अभी कोई ज़्यादा मात्रा छूट नहीं', 'Abhi koi zyada matra chhoot nahi');
  String get customersPayRegularPrice => _pick(
      'Customers pay your regular price.',
      'ग्राहक आपका आम रेट देते हैं।',
      'Customer aapka aam rate dete hain.');
  String get visibleCustomersYet => _pick('Not visible to customers yet',
      'अभी ग्राहकों को नहीं दिख रहा', 'Abhi customeron ko nahi dikh raha');
  String get productAwaitingIndependentCatalogApproval => _pick(
      'This product is awaiting independent catalog approval.',
      'यह प्रोडक्ट अलग कैटलॉग मंज़ूरी का इंतज़ार कर रहा है।',
      'Ye product alag catalog manzoori ka intezaar kar raha hai.');
  String get manageProductPhotos => _pick('Manage product photos',
      'प्रोडक्ट फोटो संभालें', 'Product photo sambhalein');
  String get editBulkDiscounts => _pick('Edit bulk discounts',
      'ज़्यादा मात्रा छूट बदलें', 'Zyada matra chhoot badlein');
  String get quantityPricing =>
      _pick('Quantity pricing', 'मात्रा रेट', 'Matra rate');
  String get setLowerPriceLargerOrders => _pick(
      'Set a lower price for larger orders.',
      'बड़े ऑर्डर के लिए कम रेट रखें।',
      'Bade order ke liye kam rate rakhein.');
  String baseLine(Object? a, Object? b) =>
      _pick('Base: $a / $b', 'आधार: $a / $b', 'Aadhar: $a / $b');
  String minimumOrderLine(Object? a) =>
      _pick('Minimum order: $a', 'कम से कम ऑर्डर: $a', 'Kam se kam order: $a');
  String discountLine(Object? a) => _pick('Discount $a', 'छूट $a', 'Chhoot $a');
  String get minimumQuantity =>
      _pick('Minimum quantity', 'कम से कम मात्रा', 'Kam se kam matra');
  String get unitPrice =>
      _pick('Unit price (₹)', 'प्रति इकाई रेट (₹)', 'Prati ikai rate (₹)');
  String get addBulkDiscount => _pick('Add bulk discount',
      'ज़्यादा मात्रा छूट जोड़ें', 'Zyada matra chhoot jodein');
  String get upDiscountsMustStartLargerQuantity => _pick(
      'Up to 12 discounts. Each must start at a larger quantity and cost no more than the previous price.',
      '12 तक छूट। हर छूट बड़ी मात्रा से शुरू हो और पिछले रेट से ज़्यादा न हो।',
      '12 tak chhoot. Har chhoot badi matra se shuru ho aur pichhle rate se zyada na ho.');
  String get removeTiers =>
      _pick('Remove all tiers', 'सभी स्तर हटाएं', 'Sabhi star hatayein');
  String get saveQuantityPricing => _pick(
      'Save quantity pricing', 'मात्रा रेट सेव करें', 'Matra rate save karein');
  String get optional => _pick('Optional', 'वैकल्पिक', 'Optional hai');
  String get selectProductCategory => _pick('Select product category',
      'प्रोडक्ट प्रकार चुनें', 'Product prakaar chunein');
  String get howSellProduct => _pick('How do you sell this product?',
      'आप यह प्रोडक्ट कैसे बेचते हैं?', 'Aap ye product kaise bechte hain?');
  String get sessionNeedsVerificationCheckAccountTry => _pick(
      'Your session needs verification. Check your account and try again.',
      'आपके सेशन की जांच चाहिए। खाता जांचकर फिर कोशिश करें।',
      'Aapke session ki check chahiye. Khata check karke phir try karein.');
  String get currentlyPermissionUploadProductPhotos => _pick(
      'You do not currently have permission to upload product photos.',
      'आपको अभी प्रोडक्ट फोटो अपलोड करने की अनुमति नहीं है।',
      'Aapko abhi product photo upload karne ki anumati nahi hai.');
  String get couldReachServerUploadPhotoCheck => _pick(
      'Could not reach the server to upload your photo. Check your connection.',
      'फोटो अपलोड करने के लिए सर्वर तक नहीं पहुंच सके। कनेक्शन जांचें।',
      'Photo upload karne ke liye server tak nahi pahunch sake. Connection check karein.');
  String get photoCouldSavedTryAnotherPhoto => _pick(
      'The photo could not be saved. Try another photo.',
      'फोटो सेव नहीं हो सका। दूसरा फोटो आज़माएं।',
      'Photo save nahi ho saka. Dusra photo aazmayein.');
  String get couldConfirmSaveRetrySameProduct => _pick(
      'We could not confirm the save. Retry the same product or close and check your products.',
      'सेव पक्का नहीं हो सका। वही प्रोडक्ट फिर भेजें या बंद करके अपने प्रोडक्ट जांचें।',
      'Save pakka nahi ho saka. Wahi product phir bhejein ya band karke apne product check karein.');
  String get couldConfirmSaveCloseCheckProduct => _pick(
      'We could not confirm the save. Close and check your product before editing again.',
      'सेव पक्का नहीं हो सका। फिर बदलने से पहले बंद करके अपना प्रोडक्ट जांचें।',
      'Save pakka nahi ho saka. Phir badalne se pehle band karke apna product check karein.');
  String get couldSaveCheckValuesRetryReview => _pick(
      'Could not save. Check all values and retry after review.',
      'सेव नहीं हो सका। सभी मान जांचकर जांच के बाद फिर कोशिश करें।',
      'Save nahi ho saka. Sabhi maan check karke check ke baad phir try karein.');
  String get closeCheckProducts => _pick('Close and check products?',
      'बंद करके प्रोडक्ट जांचें?', 'Band karke product check karein?');
  String get discardChanges =>
      _pick('Discard changes?', 'बदलाव छोड़ें?', 'Badlav chhodein?');
  String get lastSaveMaySucceededCheckProducts => _pick(
      'The last save may have succeeded. Check your products before adding or editing it again.',
      'पिछला सेव सफल हो सकता है। फिर जोड़ने या बदलने से पहले अपने प्रोडक्ट जांचें।',
      'Pichhla save safal ho sakta hai. Phir jodne ya badalne se pehle apne product check karein.');
  String get unsavedProductDetailsSelectedPhotoLost => _pick(
      'Any unsaved product details and selected photo will be lost.',
      'बिना सेव प्रोडक्ट जानकारी और चुना फोटो खो जाएगा।',
      'Bina save product jaankari aur chuna photo kho jayega.');
  String get addProduct2 =>
      _pick('Add a product', 'प्रोडक्ट जोड़ें', 'Product jodein');
  String get addClearPhotoProductDetailsPrice => _pick(
      'Add a clear photo, product details and your price.',
      'साफ फोटो, प्रोडक्ट जानकारी और अपना रेट जोड़ें।',
      'Saaf photo, product jaankari aur apna rate jodein.');
  String get productPhoto =>
      _pick('1. Product photo', '1. प्रोडक्ट फोटो', '1. Product ki photo');
  String get photoCannotDisplayed => _pick('This photo cannot be displayed.',
      'यह फोटो नहीं दिखाया जा सकता।', 'Ye photo nahi dikhaya ja sakta.');
  String get addProductPhotoOptional => _pick('Add product photo (optional)',
      'प्रोडक्ट फोटो जोड़ें (वैकल्पिक)', 'Product photo jodein (optional)');
  String get changeProductPhoto => _pick(
      'Change product photo', 'प्रोडक्ट फोटो बदलें', 'Product photo badlein');
  String get checkingPhotoSpace => _pick('Checking photo space…',
      'फोटो जगह जांच रहे हैं…', 'Photo jagah check kar rahe hain…');
  String get photoSpaceCheckedSaving => _pick(
      'Photo space will be checked when saving.',
      'सेव करते समय फोटो जगह जांची जाएगी।',
      'Save karte samay photo jagah check hogi.');
  String photoSpacesAvailableIncludingPhotosReviewLine(Object? a) => _pick(
      '$a of 12 photo spaces available, including photos in review.',
      '12 में से $a फोटो जगह उपलब्ध है, जांच वाले फोटो समेत।',
      '12 mein se $a photo jagah uplabdh hai, check wale photo samet.');
  String get checkPhotoSpace =>
      _pick('Check photo space', 'फोटो जगह जांचें', 'Photo jagah check karein');
  String get removeSelectedPhoto =>
      _pick('Remove selected photo', 'चुना फोटो हटाएं', 'Chuna photo hatayein');
  String get jpegPNGWebPOtherSupportedImages => _pick(
      'JPEG, PNG, WebP and other supported images, up to 8 MB.',
      'JPEG, PNG, WebP और अन्य समर्थित तस्वीरें, 8 MB तक।',
      'JPEG, PNG, WebP aur anya supported tasveerein, 8 MB tak.');
  String get productDetails =>
      _pick('2. Product details', '2. प्रोडक्ट जानकारी', '2. Product jaankari');
  String get category => _pick('Category *', 'प्रकार *', 'Prakaar *');
  String get selectCategory =>
      _pick('Select category', 'प्रकार चुनें', 'Prakaar chunein');
  String get findExistingProduct => _pick('Find an existing product',
      'मौजूदा प्रोडक्ट खोजें', 'Maujuda product khojein');
  String get searchApprovedProducts => _pick('Search approved products',
      'मंज़ूर प्रोडक्ट खोजें', 'Manzoor product khojein');
  String get productDetails2 =>
      _pick('Product details', 'प्रोडक्ट जानकारी', 'Product jaankari');
  String get theseDetailsReviewedCatalogTeam => _pick(
      'These details will be reviewed by the catalog team.',
      'यह जानकारी कैटलॉग टीम जांचेगी।',
      'Ye jaankari catalog team check karegi.');
  String get descriptionsSpecificationsAvailableServerYet => _pick(
      'Descriptions and specifications are not available on this server yet.',
      'विवरण और पूरी जानकारी अभी इस सर्वर पर उपलब्ध नहीं है।',
      'Vivaran aur poori jaankari abhi is server par uplabdh nahi hai.');
  String get proposeNewProductInstead => _pick('Propose a new product instead',
      'इसके बजाय नया प्रोडक्ट सुझाएं', 'Iske bajaye naya product sujhaye');
  String get howSell => _pick('How do you sell it? *',
      'आप इसे कैसे बेचते हैं? *', 'Aap ise kaise bechte hain? *');
  String get selectUnitBagKgTonnePiece => _pick(
      'Select unit (bag, kg, tonne, piece...)',
      'इकाई चुनें (बोरी, kg, टन, नग...)',
      'Ikai chunein (bori, kg, ton, nag...)');
  String soldUseAnotherUnitAddNewLine(Object? a) => _pick(
      'Sold as $a. To use another unit, add it as a new product.',
      '$a के रूप में बिकता है। दूसरी इकाई के लिए नया प्रोडक्ट जोड़ें।',
      '$a ke roop mein bikta hai. Dusri ikai ke liye naya product jodein.');
  String get priceSellingDetails => _pick('3. Price and selling details',
      '3. रेट और बिक्री जानकारी', '3. Rate aur bikri jaankari');
  String get setSellingPriceTaxPackQuantity => _pick(
      'Set your selling price, tax and pack quantity.',
      'अपना बिक्री रेट, टैक्स और पैक मात्रा रखें।',
      'Apna bikri rate, tax aur pack matra rakhein.');
  String get gstRate => _pick('GST rate *', 'GST दर *', 'GST dar *');
  String get priceAlreadyIncludesGST => _pick(
      'This price already includes GST',
      'इस रेट में GST पहले से शामिल है',
      'Is rate mein GST pehle se shamil hai');
  String get orderLimitsPrintedPrice => _pick('Order limits and printed price',
      'ऑर्डर सीमा और छपा रेट', 'Order seema aur chhapa rate');
  String get packSizeOrderLimitsLeaveThese => _pick(
      'Pack size and order limits. Leave these as 1 for most products.',
      'पैक आकार और ऑर्डर सीमा। ज़्यादातर प्रोडक्ट के लिए इन्हें 1 रखें।',
      'Pack size aur order seema. Zyadatar product ke liye inhein 1 rakhein.');
  String get retrySameProduct => _pick('Retry same product',
      'वही प्रोडक्ट फिर भेजें', 'Wahi product phir bhejein');
  String get closeCheck =>
      _pick('Close and check', 'बंद करके जांचें', 'Band karke check karein');
  String get saveChanges =>
      _pick('Save changes', 'बदलाव सेव करें', 'Badlav save karein');
  String get catalogUnavailable => _pick(
      'Catalog unavailable', 'कैटलॉग उपलब्ध नहीं', 'Catalog uplabdh nahi');
  String get retrySupplierCatalog => _pick('Retry supplier catalog',
      'दुकानदार कैटलॉग फिर देखें', 'Dukaan-daar catalog phir dekhein');
  String get recheckSupplierPermissions => _pick('Recheck supplier permissions',
      'दुकानदार अनुमति फिर जांचें', 'Dukaan-daar anumati phir check karein');
  String get eGCementSteelSand => _pick('e.g. cement, steel, sand',
      'जैसे सीमेंट, स्टील, रेत', 'Jaise cement, steel, ret');
  String searchCoversFirstProductsShownMoreLine(Object? a) => _pick(
      'Search covers only the first $a products shown. More products exist, so a missing match may still be in your catalog.',
      'खोज सिर्फ दिख रहे पहले $a प्रोडक्ट में है। और प्रोडक्ट हैं, इसलिए न मिला मिलान आपकी कैटलॉग में हो सकता है।',
      'Khoj sirf dikh rahe pehle $a product mein hai. Aur product hain, isliye na mila milaan aapki catalog mein ho sakta hai.');
  String productsLine(Object? a) =>
      _pick('$a+ products', '$a+ प्रोडक्ट', '$a+ product');
  String reviewLine(Object? a, Object? b) =>
      _pick('$a$b in review', '$a$b जांच में', '$a$b check mein');
  String get all => _pick('All', 'सभी', 'Sabhi');
  String get supplierListingsYet => _pick('No supplier listings yet',
      'अभी कोई दुकानदार लिस्टिंग नहीं', 'Abhi koi dukaan-daar listing nahi');
  String get matchingListings => _pick('No matching listings',
      'कोई मिलती लिस्टिंग नहीं', 'Koi milti listing nahi');
  String get addProductKeepWarehouse => _pick(
      'Add a product you keep in your warehouse.',
      'अपने गोदाम में रखा प्रोडक्ट जोड़ें।',
      'Apne godam mein rakha product jodein.');
  String get matchProductsShownMoreProductsExist => _pick(
      'No match in the products shown. More products exist beyond this list.',
      'दिख रहे प्रोडक्ट में कोई मिलान नहीं। इस सूची से आगे और प्रोडक्ट हैं।',
      'Dikh rahe product mein koi milaan nahi. Is list se aage aur product hain.');
  String get tryAnotherProductName => _pick('Try another product name.',
      'दूसरा प्रोडक्ट नाम आज़माएं।', 'Dusra product naam aazmayein.');
  String get listingsBecomePublicApproval => _pick(
      'Listings become public after approval.',
      'मंज़ूरी के बाद लिस्टिंग सबको दिखती है।',
      'Manzoori ke baad listing sabko dikhti hai.');
  String get selectExactMaterialOption => _pick('Select exact material option',
      'सही सामान विकल्प चुनें', 'Sahi samaan vikalp chunein');
  String get matchingApprovedProducts => _pick('No matching approved products.',
      'कोई मिलता मंज़ूर प्रोडक्ट नहीं।', 'Koi milta manzoor product nahi.');
  String get loadMoreProducts => _pick(
      'Load more products', 'और प्रोडक्ट लोड करें', 'Aur product load karein');
  String get photoSubmissions =>
      _pick('Photo submissions', 'फोटो जमा', 'Photo jama');
  String get approvedPhotosAppearSharedCatalogCannot => _pick(
      'Only approved photos appear in the shared catalog. You cannot reorder or remove another supplier’s photos.',
      'सिर्फ मंज़ूर फोटो साझा कैटलॉग में दिखते हैं। आप दूसरे दुकानदार के फोटो क्रम या हटा नहीं सकते।',
      'Sirf manzoor photo sajha catalog mein dikhte hain. Aap dusre dukaan-daar ke photo kram ya hata nahi sakte.');
  String get photoCapacityCheckedSubmitting => _pick(
      'Photo capacity is checked when submitting.',
      'जमा करते समय फोटो जगह जांची जाती है।',
      'Jama karte samay photo jagah check hoti hai.');
  String gallerySlotsAvailableIncludingPendingReviewsLine(Object? a) => _pick(
      '$a of 12 gallery slots available (including pending reviews).',
      '12 में से $a गैलरी जगह उपलब्ध है (बाकी जांच समेत)।',
      '12 mein se $a gallery jagah uplabdh hai (baaki check samet).');
  String get galleryFullWithdrawPendingPhotoAsk => _pick(
      'Gallery full. Withdraw your pending photo or ask support to review the gallery.',
      'गैलरी भरी है। अपना बाकी फोटो वापस लें या मदद टीम से गैलरी जांचने को कहें।',
      'Gallery bhari hai. Apna baaki photo wapas lein ya madad team se gallery check karne ko kahein.');
  String get uploadPhotoReview => _pick('Upload photo for review',
      'जांच के लिए फोटो अपलोड करें', 'Check ke liye photo upload karein');
  String get refreshPhotoStatus => _pick('Refresh photo status',
      'फोटो स्थिति फिर देखें', 'Photo sthiti phir dekhein');
  String get formatCannotDisplayedDevice => _pick(
      'This format cannot be displayed on this device.',
      'यह प्रारूप इस डिवाइस पर नहीं दिखाया जा सकता।',
      'Ye praaroop is device par nahi dikhaya ja sakta.');
  String get photoSubmissionsYet => _pick('No photo submissions yet.',
      'अभी कोई फोटो जमा नहीं।', 'Abhi koi photo jama nahi.');
  String get loadMorePhotoSubmissions => _pick('Load more photo submissions',
      'और फोटो जमा लोड करें', 'Aur photo jama load karein');
  String get uploadedSubmitted => _pick('Uploaded, not submitted',
      'अपलोड हुआ, जमा नहीं हुआ', 'Upload hua, jama nahi hua');
  String get awaitingApproval => _pick(
      'Awaiting approval', 'मंज़ूरी का इंतज़ार है', 'Manzoori ka intezaar hai');
  String get privatePreview =>
      _pick('Private preview', 'निजी झलक', 'Niji jhalak');
  String get submitProduct => _pick('Submit for this product',
      'इस प्रोडक्ट के लिए जमा करें', 'Is product ke liye jama karein');
  String get supplierOverview =>
      _pick('Supplier overview', 'दुकानदार सारांश', 'Dukaan-daar saaraansh');
  String get protectedBusinessFiguresRequireCurrentVerification => _pick(
      'Protected business figures require current verification.',
      'सुरक्षित व्यापार आंकड़ों के लिए मौजूदा जांच चाहिए।',
      'Surakshit vyapaar aankdon ke liye maujuda check chahiye.');
  String get dashboardUnavailable => _pick('Dashboard unavailable',
      'डैशबोर्ड उपलब्ध नहीं', 'Dashboard uplabdh nahi');
  String get couldVerifyCurrentSupplierData => _pick(
      'Could not verify current supplier data.',
      'मौजूदा दुकानदार जानकारी जांची नहीं जा सकी।',
      'Maujuda dukaan-daar jaankari check nahi ho saki.');
  String get retryDashboard =>
      _pick('Retry dashboard', 'डैशबोर्ड फिर देखें', 'Dashboard phir dekhein');
  String get newOrders2 => _pick('New orders', 'नए ऑर्डर', 'Naye order');
  String get activeOrders =>
      _pick('Active orders', 'चालू ऑर्डर', 'Chalu order');
  String get warehouses => _pick('Warehouses', 'गोदाम', 'Godam');
  String get supplierOverview2 => _pick('Your supplier overview',
      'आपका दुकानदार सारांश', 'Aapka dukaan-daar saaraansh');
  String get businessGlance => _pick(
      'Business at a glance', 'व्यापार एक नज़र में', 'Vyapaar ek nazar mein');
  String get openMoreViewCustomerRequests => _pick(
      'Open More to view customer requests',
      'ग्राहक मांग देखने के लिए और खोलें',
      'Customer maang dekhne ke liye Aur kholein');
  String get recentRecordsMeansThereMayMore => _pick(
      'Recent records only. A + means there may be more.',
      'सिर्फ हाल के रिकॉर्ड। + का मतलब और हो सकते हैं।',
      'Sirf haal ke record. + ka matlab aur ho sakte hain.');
  String get recentOrders =>
      _pick('Recent orders', 'हाल के ऑर्डर', 'Haal ke order');
  String get lastFiveOrders => _pick('Your last five orders.',
      'आपके पिछले पांच ऑर्डर।', 'Aapke pichhle paanch order.');
  String get ordersYet =>
      _pick('No orders yet', 'अभी कोई ऑर्डर नहीं', 'Abhi koi order nahi');
  String get newCustomerOrdersAppearHere => _pick(
      'New customer orders will appear here.',
      'नए ग्राहक ऑर्डर यहां दिखेंगे।',
      'Naye customer order yahan dikhenge.');
  String get viewOrders =>
      _pick('View all orders', 'सभी ऑर्डर देखें', 'Sabhi order dekhein');
  String ordersReviewLine(Object? a) => _pick('$a orders to review',
      '$a ऑर्डर जांचने हैं', '$a order check karne hain');
  String get reviewOrders =>
      _pick('Review orders', 'ऑर्डर जांचें', 'Order check karein');
  String orderLine3(Object? a) =>
      _pick('Order • $a', 'ऑर्डर • $a', 'Aapka order • $a');
  String materialLineSLine(Object? a) =>
      _pick('$a material line(s)', '$a सामान लाइन', '$a samaan line');
  String get revisionRejectedCheckDetailsPermissionsTry => _pick(
      'Revision rejected. Check the details or your permissions and try again.',
      'बदलाव मना हो गया। जानकारी या अपनी अनुमति जांचकर फिर कोशिश करें।',
      'Badlav mana ho gaya. Jaankari ya apni anumati check karke phir try karein.');
  String get submissionConfirmedRetrySameRevisionSafely => _pick(
      'Submission not confirmed. Retry the same revision safely.',
      'जमा पक्का नहीं हुआ। वही बदलाव सुरक्षित फिर भेजें।',
      'Jama pakka nahi hua. Wahi badlav surakshit phir bhejein.');
  String get submissionConfirmedRefreshHistoryLeavingScreen => _pick(
      'Submission not confirmed. Refresh history before leaving this screen.',
      'जमा पक्का नहीं हुआ। इस स्क्रीन से जाने से पहले इतिहास फिर देखें।',
      'Jama pakka nahi hua. Is screen se jaane se pehle itihaas phir dekhein.');
  String get shopHours => _pick('Shop hours', 'दुकान समय', 'Dukaan samay');
  String get deliveryETA =>
      _pick('Delivery ETA', 'डिलीवरी समय', 'Delivery samay');
  String get chooseShopSOpeningClosingTimes => _pick(
      'Choose the shop’s opening and closing times. Add more than one interval for breaks. Blank means closed.',
      'दुकान खुलने और बंद होने का समय चुनें। ब्रेक के लिए एक से ज़्यादा समय जोड़ें। खाली मतलब बंद।',
      'Dukaan khulne aur band hone ka samay chunein. Break ke liye ek se zyada samay jodein. Khaali matlab band.');
  String get addOpeningHours => _pick(
      'Add opening hours', 'खुलने का समय जोड़ें', 'Khulne ka samay jodein');
  String get closedDay =>
      _pick('Closed all day', 'पूरे दिन बंद', 'Poore din band');
  String get addClosureDate =>
      _pick('Add closure date', 'बंद तारीख जोड़ें', 'Band tareekh jodein');
  String get clearClosureDates => _pick(
      'Clear closure dates', 'बंद तारीख साफ करें', 'Band tareekh saaf karein');
  String get approvedOffer =>
      _pick('Approved offer', 'मंज़ूर रेट', 'Manzoor rate');
  String get chooseApprovedMaterialOffer => _pick(
      'Choose an approved material offer',
      'मंज़ूर सामान रेट चुनें',
      'Manzoor samaan rate chunein');
  String get searchApprovedOffers => _pick(
      'Search approved offers', 'मंज़ूर रेट खोजें', 'Manzoor rate khojein');
  String get activeDeliveryRate =>
      _pick('Active delivery rate', 'चालू डिलीवरी रेट', 'Chalu delivery rate');
  String validLine(Object? a) =>
      _pick('Valid from: $a', 'इससे मान्य: $a', 'Isse maanya: $a');
  String validUntilLine2(Object? a) =>
      _pick('Valid until: $a', 'इस तक मान्य: $a', 'Is tak maanya: $a');
  String get couldVerifySavedRevisionsDeviceReopen => _pick(
      'Could not verify saved revisions on this device. Reopen this screen before submitting.',
      'इस डिवाइस पर सेव बदलाव जांचे नहीं जा सके। जमा करने से पहले यह स्क्रीन फिर खोलें।',
      'Is device par save badlav check nahi ho sake. Jama karne se pehle ye screen phir kholein.');
  String get earlierRevisionAwaitingConfirmationRetrySame => _pick(
      'An earlier revision is awaiting confirmation. Retry the same saved request; do not enter another one.',
      'पहला बदलाव पुष्टि का इंतज़ार कर रहा है। वही सेव मांग फिर भेजें; दूसरी न डालें।',
      'Pehla badlav pushti ka intezaar kar raha hai. Wahi save maang phir bhejein; dusri na daalein.');
  String get serverSupportSafeRevisionSubmissionHistory => _pick(
      'This server does not support safe revision submission. History is read-only.',
      'यह सर्वर सुरक्षित बदलाव जमा नहीं करता। इतिहास सिर्फ पढ़ने के लिए है।',
      'Ye server surakshit badlav jama nahi karta. Itihaas sirf padhne ke liye hai.');
  String get submitAvailabilityRevision => _pick('Submit availability revision',
      'उपलब्धता बदलाव जमा करें', 'Uplabdhata badlav jama karein');
  String get refreshReviewHistory => _pick('Refresh review history',
      'जांच इतिहास फिर देखें', 'Check itihaas phir dekhein');
  String get retrySameRevision => _pick(
      'Retry same revision', 'वही बदलाव फिर भेजें', 'Wahi badlav phir bhejein');
  String get revisionsRecorded => _pick('No revisions recorded.',
      'कोई बदलाव दर्ज नहीं।', 'Koi badlav darj nahi.');
  String revisionLine(Object? a, Object? b) =>
      _pick('Revision $a · $b', 'बदलाव $a · $b', 'Badlav $a · $b');
  String effectiveLine(Object? a) =>
      _pick('Effective: $a', 'लागू: $a', 'Lagu: $a');
  String get awaitingReview =>
      _pick('Awaiting review', 'जांच का इंतज़ार है', 'Check ka intezaar hai');
  String maximumDispatchMinTransitMinLine(
          Object? a, Object? b, Object? c, Object? d, Object? e, Object? f) =>
      _pick(
          'Maximum $a $b · Dispatch $c–$d min · Transit $e–$f min',
          'ज़्यादा से ज़्यादा $a $b · भेजना $c–$d min · रास्ता $e–$f min',
          'Zyada se zyada $a $b · Bhejna $c–$d min · Raasta $e–$f min');
  String get loadMoreRevisions => _pick(
      'Load more revisions', 'और बदलाव लोड करें', 'Aur badlav load karein');
  String get couldLoadRequestsTryAgain => _pick(
      'Could not load requests. Try again.',
      'मांग लोड नहीं हुई। फिर कोशिश करें।',
      'Maang load nahi hui. Phir try karein.');
  String get confirmDeliveryWindowCustomerPlaceOrder => _pick(
      'Confirm a delivery window so the customer can place the order. Times are in IST.',
      'ग्राहक ऑर्डर कर सके, इसलिए डिलीवरी समय पक्का करें। समय IST में है।',
      'Customer order kar sake, isliye delivery samay pakka karein. Samay IST mein hai.');
  String get openDeliveryRequests => _pick('No open delivery requests.',
      'कोई खुली डिलीवरी मांग नहीं।', 'Koi khuli delivery maang nahi.');
  String get moreRequests =>
      _pick('More requests', 'और मांगें', 'Aur maangein');
  String quoteExpiresLine(Object? a) =>
      _pick('Quote expires: $a', 'कोटेशन खत्म: $a', 'Quotation khatam: $a');
  String get withdrawnCustomerNeedsNewQuote => _pick(
      'Withdrawn. Customer needs a new quote.',
      'वापस लिया। ग्राहक को नया कोटेशन चाहिए।',
      'Wapas liya. Customer ko naya quotation chahiye.');
  String get chooseDeliveryWindow => _pick(
      'Choose delivery window', 'डिलीवरी समय चुनें', 'Delivery samay chunein');
  String get withdrawConfirmation =>
      _pick('Withdraw confirmation', 'पुष्टि वापस लें', 'Pushti wapas lein');
  String get settingsWereConfirmedRefreshTryingAgain => _pick(
      'Settings were not confirmed. Refresh before trying again.',
      'सेटिंग पक्की नहीं हुई। फिर कोशिश से पहले फिर देखें।',
      'Setting pakki nahi hui. Phir try se pehle phir dekhein.');
  String get serviceableCitiesAvailableContactSplyzoAdmin => _pick(
      'No serviceable cities available. Contact Splyzo admin.',
      'कोई सेवा योग्य शहर उपलब्ध नहीं। Splyzo एडमिन से संपर्क करें।',
      'Koi seva yogya sheher uplabdh nahi. Splyzo admin se sampark karein.');
  String get addDeliveryArea => _pick(
      'Add delivery area', 'डिलीवरी इलाका जोड़ें', 'Delivery ilaaka jodein');
  String get chooseCityDeliveryAreaApprovedSplyzo => _pick(
      'Choose a city and delivery area approved by Splyzo.',
      'Splyzo से मंज़ूर शहर और डिलीवरी इलाका चुनें।',
      'Splyzo se manzoor sheher aur delivery ilaaka chunein.');
  String get couldVerifyActiveAreas => _pick('Could not verify active areas.',
      'चालू इलाके जांचे नहीं जा सके।', 'Chalu ilaake check nahi ho sake.');
  String get activeSplyzoAreasCity => _pick(
      'No active Splyzo areas in this city.',
      'इस शहर में कोई चालू Splyzo इलाका नहीं।',
      'Is sheher mein koi chalu Splyzo ilaaka nahi.');
  String get approvedArea =>
      _pick('Approved area', 'मंज़ूर इलाका', 'Manzoor ilaaka');
  String pinsLine(Object? a, Object? b) =>
      _pick('$a • $b PINs', '$a • $b PIN कोड', '$a • $b PIN code');
  String get minimumOrderAmount2 => _pick('Minimum order amount (₹)',
      'कम से कम ऑर्डर रकम (₹)', 'Kam se kam order rakam (₹)');
  String get eG =>
      _pick('e.g. 150 or 150.50', 'जैसे 150 या 150.50', 'Jaise 150 ya 150.50');
  String get startDeliveringHere => _pick('Start delivering here',
      'यहां डिलीवरी शुरू करें', 'Yahan delivery shuru karein');
  String get minimum => _pick('Minimum (₹)', 'कम से कम (₹)', 'Kam se kam (₹)');
  String get enableArea =>
      _pick('Enable area?', 'इलाका चालू करें?', 'Ilaaka chalu karein?');
  String get disableArea =>
      _pick('Disable area?', 'इलाका बंद करें?', 'Ilaaka band karein?');
  String enableSupplierCoverageLine(Object? a) => _pick(
      'Enable supplier coverage in $a?',
      '$a में दुकानदार कवरेज चालू करें?',
      '$a mein dukaan-daar coverage chalu karein?');
  String stopOfferingNewDeliveriesLine(Object? a) => _pick(
      'Stop offering new deliveries to $a?',
      '$a को नई डिलीवरी देना बंद करें?',
      '$a ko nayi delivery dena band karein?');
  String get enable => _pick('Enable', 'चालू करें', 'Chalu karein');
  String get disable => _pick('Disable', 'बंद करें', 'Band karein');
  String get flatDeliveryFee => _pick(
      'Flat delivery fee', 'एक जैसा डिलीवरी चार्ज', 'Ek jaisa delivery charge');
  String get freightRevalidatedCheckoutDistanceWeightPricing => _pick(
      'Freight is revalidated at checkout. Distance or weight pricing is not available here.',
      'चेकआउट पर भाड़ा फिर जांचा जाता है। दूरी या वज़न रेट यहां उपलब्ध नहीं है।',
      'Checkout par bhaada phir check hota hai. Doori ya wazan rate yahan uplabdh nahi hai.');
  String get baseFreight =>
      _pick('Base freight (₹)', 'आधार भाड़ा (₹)', 'Aadhar bhaada (₹)');
  String get handlingFee =>
      _pick('Handling fee (₹)', 'संभाल चार्ज (₹)', 'Sambhal charge (₹)');
  String get freeDeliveryAboveOptional => _pick(
      'Free delivery above (₹), optional',
      'इससे ऊपर मुफ्त डिलीवरी (₹), वैकल्पिक',
      'Isse upar muft delivery (₹), optional');
  String get saveFlatFreight => _pick('Save flat freight',
      'एक जैसा भाड़ा सेव करें', 'Ek jaisa bhaada save karein');
  String get deliverySettingsUnavailable => _pick(
      'Delivery settings unavailable',
      'डिलीवरी सेटिंग उपलब्ध नहीं',
      'Delivery setting uplabdh nahi');
  String get deliveryCoverage =>
      _pick('Delivery coverage', 'डिलीवरी कवरेज', 'Delivery coverage (ilaka)');
  String activeAreasLine(Object? a) =>
      _pick('$a active areas', '$a चालू इलाके', '$a chalu ilaake');
  String get customersSeeFinalDeliveryChargeCheckout => _pick(
      'Customers see the final delivery charge at checkout.',
      'ग्राहक चेकआउट पर अंतिम डिलीवरी चार्ज देखते हैं।',
      'Customer checkout par antim delivery charge dekhte hain.');
  String get storeHoursDeliveryTime => _pick('Store hours & delivery time',
      'दुकान समय और डिलीवरी समय', 'Dukaan samay aur delivery samay');
  String get deliveryAreas2 => _pick(
      'Your delivery areas', 'आपके डिलीवरी इलाके', 'Aapke delivery ilaake');
  String get seeChangeDeliveryFeesArea => _pick(
      'See and change delivery fees for each area.',
      'हर इलाके के डिलीवरी चार्ज देखें और बदलें।',
      'Har ilaake ke delivery charge dekhein aur badlein.');
  String get deliveryAreasConfigured => _pick('No delivery areas configured',
      'कोई डिलीवरी इलाका नहीं बना', 'Koi delivery ilaaka nahi bana');
  String get chooseActiveAdminApprovedCityPIN => _pick(
      'Choose an active admin-approved city and PIN area to get started.',
      'शुरू करने के लिए चालू एडमिन-मंज़ूर शहर और PIN इलाका चुनें।',
      'Shuru karne ke liye chalu admin-manzoor sheher aur PIN ilaaka chunein.');
  String get serving => _pick('Serving', 'सेवा चालू', 'Seva chalu');
  String get paused => _pick('Paused', 'रुका हुआ', 'Ruka hua');
  String get deliveryFeeSet => _pick('Delivery fee not set.',
      'डिलीवरी चार्ज नहीं रखा।', 'Delivery charge nahi rakha.');
  String get deliveryFeeNeedsSeparateQuote => _pick(
      'Delivery fee needs a separate quote',
      'डिलीवरी चार्ज के लिए अलग कोटेशन चाहिए',
      'Delivery charge ke liye alag quotation chahiye');
  String baseDeliveryLine(Object? a) =>
      _pick('Base delivery: $a', 'आधार डिलीवरी: $a', 'Aadhar delivery: $a');
  String handlingLine(Object? a) =>
      _pick('Handling: $a', 'संभाल: $a', 'Sambhal: $a');
  String freeAboveLine(Object? a) =>
      _pick('Free above $a', '$a से ऊपर मुफ्त', '$a se upar muft');
  String get truckDeliveryCharges => _pick(
      'Truck delivery charges', 'ट्रक डिलीवरी चार्ज', 'Truck delivery charge');
  String get pauseArea => _pick('Pause area', 'इलाका रोकें', 'Ilaaka rokein');
  String get enableArea2 =>
      _pick('Enable area', 'इलाका चालू करें', 'Ilaaka chalu karein');
  String get manageArea =>
      _pick('Manage area', 'इलाका संभालें', 'Ilaaka sambhalein');
  String get savingMayCompletedCloseRefreshDelivery => _pick(
      'Saving may have completed. Close and refresh delivery settings before retrying.',
      'सेव पूरा हो सकता है। फिर कोशिश से पहले बंद करके डिलीवरी सेटिंग फिर देखें।',
      'Save poora ho sakta hai. Phir try se pehle band karke delivery setting phir dekhein.');
  String get tariffWasConfirmedCheckAccessVehicle => _pick(
      'Tariff was not confirmed. Check your access, vehicle capacities and amounts.',
      'दर पक्की नहीं हुई। अपना एक्सेस, गाड़ी क्षमता और रकम जांचें।',
      'Dar pakki nahi hui. Apna access, gaadi kshamata aur rakam check karein.');
  String get truckFreightTariff =>
      _pick('Truck freight tariff', 'ट्रक भाड़ा दर', 'Truck bhaada dar');
  String get replacesActiveTariffAreaCustomersReceive => _pick(
      'Replaces the active tariff for this area. Customers receive the calculated freight in an RFQ quotation. Route distance must be verified by your team.',
      'इस इलाके की चालू दर बदलता है। ग्राहक को RFQ कोटेशन में हिसाब भाड़ा मिलता है। रास्ता दूरी आपकी टीम को जांचनी होगी।',
      'Is ilaake ki chalu dar badalta hai. Customer ko RFQ quotation mein hisaab bhaada milta hai. Raasta doori aapki team ko check karni hogi.');
  String get saveFreightTariff => _pick(
      'Save freight tariff', 'भाड़ा दर सेव करें', 'Bhaada dar save karein');
  String get verifiedDeliveredShipment => _pick('Verified delivered shipment',
      'जांची डिलीवर शिपमेंट', 'Check ki deliver shipment');
  String get cashReceiptNumber =>
      _pick('Cash receipt number', 'कैश रसीद नंबर', 'Cash raseed number');
  String get noteOptional =>
      _pick('Note (optional)', 'नोट (वैकल्पिक)', 'Note (optional hai)');
  String get receiptAcceptedConfirmCustomerCODSelection => _pick(
      'Receipt not accepted. Confirm customer COD selection, delivery and reference.',
      'रसीद मंज़ूर नहीं हुई। ग्राहक COD चुनाव, डिलीवरी और नंबर पक्का करें।',
      'Raseed manzoor nahi hui. Customer COD chunav, delivery aur number pakka karein.');
  String get submitCashRecord => _pick(
      'Submit cash record', 'कैश रिकॉर्ड जमा करें', 'Cash record jama karein');
  String get financeAccessRestricted => _pick('Finance access restricted',
      'पेमेंट एक्सेस सीमित है', 'Payment access seemit hai');
  String get approvedFinanceFulfillmentRolesMayView => _pick(
      'Only approved finance or fulfillment roles may view this workspace.',
      'सिर्फ मंज़ूर पेमेंट या डिलीवरी भूमिका वाले यह जगह देख सकते हैं।',
      'Sirf manzoor payment ya delivery bhoomika wale ye jagah dekh sakte hain.');
  String get financeUnavailable => _pick(
      'Finance unavailable', 'पेमेंट उपलब्ध नहीं', 'Payment uplabdh nahi');
  String get recheckAccess =>
      _pick('Recheck access', 'एक्सेस फिर जांचें', 'Access phir check karein');
  String get transferMarkedProcessedMayReachedBank => _pick(
      'A transfer marked processed may not have reached your bank yet.',
      'किया गया ट्रांसफर अभी आपके बैंक नहीं पहुंचा हो सकता है।',
      'Kiya gaya transfer abhi aapke bank nahi pahuncha ho sakta hai.');
  String get cashCollectedDeliveryNeedsFinanceApproval => _pick(
      'Cash collected at delivery needs finance approval.',
      'डिलीवरी पर जमा कैश के लिए पेमेंट मंज़ूरी चाहिए।',
      'Delivery par jama cash ke liye payment manzoori chahiye.');
  String get settlementStatements =>
      _pick('Settlement statements', 'निपटान विवरण', 'Niptaan vivaran');
  String get latestApprovedPaymentStatements => _pick(
      'Your latest approved payment statements.',
      'आपके नए मंज़ूर पेमेंट विवरण।',
      'Aapke naye manzoor payment vivaran.');
  String get settlementStatements2 => _pick('No settlement statements',
      'कोई निपटान विवरण नहीं', 'Koi niptaan vivaran nahi');
  String get independentlyApprovedFinanceStatementsAppear => _pick(
      'Only independently approved finance statements appear here.',
      'सिर्फ अलग से मंज़ूर पेमेंट विवरण यहां दिखते हैं।',
      'Sirf alag se manzoor payment vivaran yahan dikhte hain.');
  String grossCommissionLine(Object? a, Object? b) => _pick(
      'Gross: $a · Commission: $b',
      'कुल: $a · कमीशन: $b',
      'Kul: $a · Commission: $b');
  String refundAllocationLine(Object? a) =>
      _pick('Refund allocation: $a', 'रिफंड हिस्सा: $a', 'Refund hissa: $a');
  String transferStatusLine(Object? a) => _pick(
      'Transfer status: $a', 'ट्रांसफर स्थिति: $a', 'Transfer sthiti: $a');
  String get bankDepositConfirmedYet => _pick('Bank deposit not confirmed yet.',
      'बैंक जमा अभी पक्का नहीं हुआ।', 'Bank jama abhi pakka nahi hua.');
  String get commissionDueCashOrders => _pick('Commission due on cash orders',
      'कैश ऑर्डर पर कमीशन बाकी', 'Cash order par commission baaki');
  String get commissionDueCashOrdersReported => _pick(
      'No commission due on cash orders reported.',
      'कैश ऑर्डर पर कोई कमीशन बाकी नहीं बताया गया।',
      'Cash order par koi commission baaki nahi bataya gaya.');
  String commissionLine(Object? a) =>
      _pick('Commission: $a', 'कमीशन: $a', 'Commission kata: $a');
  String offsetLine(Object? a, Object? b) =>
      _pick('Offset: $a · $b', 'समायोजन: $a · $b', 'Samaayojan: $a · $b');
  String get savedBankAccounts =>
      _pick('Saved bank accounts', 'सेव बैंक खाते', 'Save bank khate');
  String get verifiedBankAccountRecord => _pick(
      'No verified bank account on record.',
      'रिकॉर्ड पर कोई जांचा बैंक खाता नहीं।',
      'Record par koi check kiya bank khata nahi.');
  String bankLine(Object? a) =>
      _pick('Bank: $a', 'बैंक: $a', 'Bank ka naam: $a');
  String get maskedAccountUnavailable => _pick('Masked account unavailable',
      'छिपा खाता उपलब्ध नहीं', 'Chhupa khata uplabdh nahi');
  String get validatedBankVerification => _pick(
      'Validated by bank verification',
      'बैंक जांच से मान्य',
      'Bank check se maanya');
  String get approvedPayouts => _pick('Not approved for payouts',
      'पेआउट के लिए मंज़ूर नहीं', 'Payout ke liye manzoor nahi');
  String get bankTransferStatus => _pick(
      'Bank transfer status', 'बैंक ट्रांसफर स्थिति', 'Bank transfer sthiti');
  String get bankTransferRequestsRecorded => _pick(
      'No bank transfer requests recorded.',
      'कोई बैंक ट्रांसफर मांग दर्ज नहीं।',
      'Koi bank transfer maang darj nahi.');
  String providerStatusLine(Object? a) => _pick('Provider status: $a',
      'देने वाले की स्थिति: $a', 'Dene wale ki sthiti: $a');
  String evidenceLine(Object? a) =>
      _pick('Evidence: $a', 'सबूत: $a', 'Saboot: $a');
  String destinationLine(Object? a) =>
      _pick('Destination: $a', 'जगह: $a', 'Jagah: $a');
  String get providerStatusBankStatement => _pick(
      'Provider status is not a bank statement.',
      'देने वाले की स्थिति बैंक विवरण नहीं है।',
      'Dene wale ki sthiti bank vivaran nahi hai.');
  String get orderPayments =>
      _pick('Order payments', 'ऑर्डर पेमेंट', 'Order payment');
  String get actualSupplierOrdersVerifiedFinancialDocuments => _pick(
      'Only actual supplier orders and verified financial documents.',
      'सिर्फ असली दुकानदार ऑर्डर और जांचे पेमेंट कागज़।',
      'Sirf asli dukaan-daar order aur check kiye payment kagaz.');
  String get eligibleOrderRecordsAvailable => _pick(
      'No eligible order records are available.',
      'कोई योग्य ऑर्डर रिकॉर्ड उपलब्ध नहीं है।',
      'Koi yogya order record uplabdh nahi hai.');
  String get selectOrder =>
      _pick('Select order', 'ऑर्डर चुनें', 'Order chunein');
  String couldLoadLine2(Object? a) =>
      _pick('$a could not load.', '$a लोड नहीं हुआ।', '$a load nahi hua.');
  String get retryOrderRecords => _pick('Retry order records',
      'ऑर्डर रिकॉर्ड फिर देखें', 'Order record phir dekhein');
  String get gstInvoices => _pick('GST invoices', 'GST बिल', 'GST bill');
  String get couldCheckInvoicesTryAgain => _pick(
      'Could not check invoices. Try again',
      'बिल जांचे नहीं जा सके। फिर कोशिश करें',
      'Bill check nahi ho sake. Phir try karein');
  String get issuedGSTDocumentYet => _pick('No issued GST document yet.',
      'अभी कोई GST कागज़ जारी नहीं हुआ।', 'Abhi koi GST kagaz jaari nahi hua.');
  String taxableLine(Object? a) =>
      _pick('Taxable: $a', 'टैक्स योग्य: $a', 'Tax yogya: $a');
  String totalLine(Object? a) => _pick('Total: $a', 'कुल: $a', 'Kul: $a');
  String get legalInvoiceDataBackendIssuedPDF => _pick(
      'Legal invoice data is backend-issued; no PDF export endpoint is assumed.',
      'कानूनी बिल जानकारी सर्वर से जारी है; कोई PDF निर्यात नहीं माना गया है।',
      'Kanooni bill jaankari server se jaari hai; koi PDF niryat nahi maana gaya hai.');
  String get issueGSTInvoice =>
      _pick('Issue GST invoice', 'GST बिल जारी करें', 'GST bill jaari karein');
  String get creditNotesReceivedReturns => _pick(
      'Credit notes for received returns',
      'मिली वापसी के लिए क्रेडिट नोट',
      'Mili wapsi ke liye credit note');
  String get fullReturnIndependentIssuerRequired => _pick(
      'Full-return only; independent issuer required.',
      'सिर्फ पूरी वापसी; अलग जारी करने वाला चाहिए।',
      'Sirf poori wapsi; alag jaari karne wala chahiye.');
  String get requestStatutoryGSTCreditNote => _pick(
      'Request statutory GST credit note',
      'कानूनी GST क्रेडिट नोट मांगें',
      'Kanooni GST credit note maangein');
  String get recordedCODCollections =>
      _pick('Recorded COD collections', 'दर्ज COD जमा', 'Darj COD jama');
  String get codCashReceiptRecorded => _pick('No COD cash receipt recorded.',
      'कोई COD कैश रसीद दर्ज नहीं।', 'Koi COD cash raseed darj nahi.');
  String supplierHeldLine(Object? a) => _pick(
      'Supplier held: $a', 'दुकानदार के पास: $a', 'Dukaan-daar ke paas: $a');
  String independentReviewLine(Object? a) =>
      _pick('Independent review: $a', 'अलग जांच: $a', 'Alag check: $a');
  String get claimRecordedCashYetVerified => _pick(
      'Claim recorded, cash is not yet verified.',
      'दावा दर्ज है, कैश अभी जांचा नहीं गया।',
      'Daava darj hai, cash abhi check nahi hua.');
  String get recordCashCollectedDelivery => _pick(
      'Record cash collected at delivery',
      'डिलीवरी पर जमा कैश दर्ज करें',
      'Delivery par jama cash darj karein');
  String get staffDeliveryPermissionsRecordCashCollection => _pick(
      'Only staff with delivery permissions can record cash collection.',
      'सिर्फ डिलीवरी अनुमति वाले कर्मचारी कैश जमा दर्ज कर सकते हैं।',
      'Sirf delivery anumati wale karmchaari cash jama darj kar sakte hain.');
  String get warehouseCode =>
      _pick('Warehouse code', 'गोदाम कोड', 'Godam code');
  String get warehouseName =>
      _pick('Warehouse name', 'गोदाम नाम', 'Godam naam');
  String get createInactive =>
      _pick('Create inactive', 'बंद बनाएं', 'Band banayein');
  String get activateWarehouse =>
      _pick('Activate warehouse?', 'गोदाम चालू करें?', 'Godam chalu karein?');
  String get deactivateWarehouse =>
      _pick('Deactivate warehouse?', 'गोदाम बंद करें?', 'Godam band karein?');
  String enableVerifiedStockOperationsLine(Object? a) => _pick(
      'Enable $a for verified stock operations?',
      'जांचे स्टॉक काम के लिए $a चालू करें?',
      'Check kiye stock kaam ke liye $a chalu karein?');
  String deactivateStockWarehouseCannotDispatchedUntilLine(Object? a) => _pick(
      'Deactivate $a? Stock in this warehouse cannot be dispatched until re-activated.',
      '$a बंद करें? फिर चालू होने तक इस गोदाम का स्टॉक नहीं भेजा जा सकता।',
      '$a band karein? Phir chalu hone tak is godam ka stock nahi bheja ja sakta.');
  String get activate => _pick('Activate', 'चालू करें', 'Chalu karein');
  String get deactivate => _pick('Deactivate', 'बंद करें', 'Band karein');
  String get movementsUnavailable => _pick(
      'Movements unavailable', 'हलचल उपलब्ध नहीं', 'Halchal uplabdh nahi');
  String get refreshSupplierPermissionsTryAgain => _pick(
      'Refresh your supplier permissions and try again.',
      'अपनी दुकानदार अनुमति फिर देखकर कोशिश करें।',
      'Apni dukaan-daar anumati phir dekhkar try karein.');
  String movementsLine(Object? a) =>
      _pick('Movements • $a', 'हलचल • $a', 'Halchal • $a');
  String get inventoryUnavailable =>
      _pick('Inventory unavailable', 'स्टॉक उपलब्ध नहीं', 'Stock uplabdh nahi');
  String get retryInventory =>
      _pick('Retry inventory', 'स्टॉक फिर देखें', 'Stock phir dekhein');
  String get warehouseStock =>
      _pick('Warehouse stock', 'गोदाम स्टॉक', 'Godam stock');
  String get stockHeldCustomerOrdersCannotMoved => _pick(
      'Stock held for customer orders cannot be moved.',
      'ग्राहक ऑर्डर के लिए रखा स्टॉक नहीं हटाया जा सकता।',
      'Customer order ke liye rakha stock nahi hataya ja sakta.');
  String get updateStock =>
      _pick('Update stock', 'स्टॉक बदलें', 'Stock badlein');
  String get addWarehouse =>
      _pick('Add warehouse', 'गोदाम जोड़ें', 'Godam jodein');
  String get moveStock => _pick('Move stock', 'स्टॉक हटाएं', 'Stock hatayein');
  String get warehousesCurrentStatus => _pick(
      'Your warehouses and their current status.',
      'आपके गोदाम और उनकी मौजूदा स्थिति।',
      'Aapke godam aur unki maujuda sthiti.');
  String get warehousesYet =>
      _pick('No warehouses yet', 'अभी कोई गोदाम नहीं', 'Abhi koi godam nahi');
  String get createWarehouseActivatePostingStock => _pick(
      'Create a warehouse and activate it before posting stock.',
      'गोदाम बनाएं और स्टॉक डालने से पहले चालू करें।',
      'Godam banayein aur stock daalne se pehle chalu karein.');
  String get active => _pick('Active', 'चालू', 'Chalu');
  String get inactive => _pick('Inactive', 'बंद', 'Band');
  String get stockHistory =>
      _pick('Stock history', 'स्टॉक इतिहास', 'Stock itihaas');
  String get availableStock =>
      _pick('Available stock', 'उपलब्ध स्टॉक', 'Uplabdh stock');
  String get seeTotalStockStockHeldOrders => _pick(
      'See total stock, stock held for orders and available stock.',
      'कुल स्टॉक, ऑर्डर के लिए रखा स्टॉक और उपलब्ध स्टॉक देखें।',
      'Kul stock, order ke liye rakha stock aur uplabdh stock dekhein.');
  String get stockPosted =>
      _pick('No stock posted', 'कोई स्टॉक नहीं डाला', 'Koi stock nahi daala');
  String get approvedSuppliersRecordReceiptsActiveWarehouses => _pick(
      'Approved suppliers can record receipts in active warehouses.',
      'मंज़ूर दुकानदार चालू गोदाम में रसीद दर्ज कर सकते हैं।',
      'Manzoor dukaan-daar chalu godam mein raseed darj kar sakte hain.');
  String get warehouseUnavailable =>
      _pick('Warehouse unavailable', 'गोदाम उपलब्ध नहीं', 'Godam uplabdh nahi');
  String heldOrdersLine(Object? a) => _pick(
      'Held for orders: $a', 'ऑर्डर के लिए रखा: $a', 'Order ke liye rakha: $a');
  String availableLine2(Object? a) =>
      _pick('Available: $a', 'उपलब्ध: $a', 'Uplabdh: $a');
  String get addStock => _pick('Add stock', 'स्टॉक जोड़ें', 'Stock jodein');
  String get removeDamagedStock =>
      _pick('Remove damaged stock', 'टूटा स्टॉक हटाएं', 'Toota stock hatayein');
  String get correctStockIncrease => _pick('Correct stock: increase',
      'स्टॉक ठीक करें: बढ़ाएं', 'Stock theek karein: badhayein');
  String get correctStockDecrease => _pick('Correct stock: decrease',
      'स्टॉक ठीक करें: घटाएं', 'Stock theek karein: ghatayein');
  String get chooseProduct =>
      _pick('Choose a product', 'प्रोडक्ट चुनें', 'Product chunein');
  String get leaveStockEntry => _pick('Leave this stock entry?',
      'यह स्टॉक एंट्री छोड़ें?', 'Ye stock entry chhodein?');
  String get checkStockHistoryMakingAnotherEntry => _pick(
      'Check your stock history before making another entry. Do not assume this entry was not saved.',
      'दूसरी एंट्री करने से पहले अपना स्टॉक इतिहास जांचें। यह न मानें कि यह एंट्री सेव नहीं हुई।',
      'Dusri entry karne se pehle apna stock itihaas check karein. Ye na maanein ki ye entry save nahi hui.');
  String get detailsEnteredBeenSaved => _pick(
      'The details you entered have not been saved.',
      'आपकी डाली जानकारी सेव नहीं हुई है।',
      'Aapki daali jaankari save nahi hui hai.');
  String get closeRefresh => _pick(
      'Close and refresh', 'बंद करके फिर देखें', 'Band karke phir dekhein');
  String get productWarehouse => _pick('1. Product and warehouse',
      '1. प्रोडक्ट और गोदाम', '1. Product aur godam');
  String get chooseWhereWantChangeStock => _pick(
      'Choose where you want to change stock.',
      'चुनें आप कहां स्टॉक बदलना चाहते हैं।',
      'Chunein aap kahan stock badalna chahte hain.');
  String get chooseProduct2 =>
      _pick('Choose product', 'प्रोडक्ट चुनें', 'Product chunein');
  String get warehouse => _pick('From warehouse', 'गोदाम से', 'Godam se');
  String get warehouse2 => _pick('Warehouse', 'गोदाम', 'Godam');
  String get warehouse3 => _pick('To warehouse', 'गोदाम तक', 'Godam tak');
  String get availableStockCheckedSave => _pick(
      'Available stock will be checked when you save.',
      'सेव करते समय उपलब्ध स्टॉक जांचा जाएगा।',
      'Save karte samay uplabdh stock check hoga.');
  String availableHereLine(Object? a, Object? b) => _pick(
      'Available here: $a $b', 'यहां उपलब्ध: $a $b', 'Yahan uplabdh: $a $b');
  String get stockChange =>
      _pick('2. Stock change', '2. स्टॉक बदलाव', '2. Stock badlav');
  String get whatWant => _pick('What do you want to do?',
      'आप क्या करना चाहते हैं?', 'Aap kya karna chahte hain?');
  String get reasonChange =>
      _pick('Reason for change', 'बदलाव का कारण', 'Badlav ka kaaran');
  String get eGNewDeliveryWholesaler => _pick(
      'e.g. New delivery from wholesaler',
      'जैसे थोक वाले से नई डिलीवरी',
      'Jaise thok wale se nayi delivery');
  String get reviewStockChange => _pick(
      'Review stock change', 'स्टॉक बदलाव जांचें', 'Stock badlav check karein');
  String get retrySameEntry => _pick(
      'Retry same entry', 'वही एंट्री फिर भेजें', 'Wahi entry phir bhejein');
  String get verificationDocuments =>
      _pick('Verification documents', 'जांच कागज़', 'Check kagaz');
  String get uploadVerificationDocument => _pick('Upload verification document',
      'जांच कागज़ अपलोड करें', 'Check kagaz upload karein');
  String get privatePDFJPEGPNGUpMB => _pick(
      'Private PDF, JPEG or PNG • Up to 10 MB',
      'निजी PDF, JPEG या PNG • 10 MB तक',
      'Niji PDF, JPEG ya PNG • 10 MB tak');
  String get documentType =>
      _pick('Document type', 'कागज़ प्रकार', 'Kagaz prakaar');
  String get chooseDocument =>
      _pick('Choose document', 'कागज़ चुनें', 'Kagaz chunein');
  String get changeDocument =>
      _pick('Change document', 'कागज़ बदलें', 'Kagaz badlein');
  String get uploadDocument =>
      _pick('Upload document', 'कागज़ अपलोड करें', 'Kagaz upload karein');
  String get accountAuthorizedReviewersAccessFileUploading => _pick(
      'Only your account and authorized reviewers can access this file. Uploading does not approve your business.',
      'सिर्फ आपका खाता और मंज़ूर जांचने वाले यह फाइल देख सकते हैं। अपलोड करने से आपका व्यापार मंज़ूर नहीं होता।',
      'Sirf aapka khata aur manzoor check karne wale ye file dekh sakte hain. Upload karne se aapka vyapaar manzoor nahi hota.');
  String get signAgainViewingPrivateApplications => _pick(
      'Sign in again before viewing your private applications.',
      'अपनी निजी अर्ज़ियां देखने से पहले फिर लॉगिन करें।',
      'Apni niji arziyaan dekhne se pehle phir login karein.');
  String get supplierRegistration => _pick('Supplier registration',
      'दुकानदार रजिस्ट्रेशन', 'Dukaan-daar registration');
  String get growSplyzo => _pick(
      'Grow with Splyzo', 'Splyzo के साथ बढ़ें', 'Splyzo ke saath badhein');
  String get registerConstructionMaterialBusinessFollowIndependent => _pick(
      'Register your construction-material business and follow independent verification.',
      'अपना निर्माण-सामान व्यापार दर्ज करें और अलग जांच देखें।',
      'Apna nirmaan-samaan vyapaar darj karein aur alag check dekhein.');
  String get applications2 =>
      _pick('All applications', 'सभी अर्ज़ियां', 'Sabhi arziyaan');
  String get applications3 =>
      _pick('Your applications', 'आपकी अर्ज़ियां', 'Aapki arziyaan');
  String get applicationYet =>
      _pick('No application yet', 'अभी कोई अर्ज़ी नहीं', 'Abhi koi arzi nahi');
  String get startVerifiedBusinessGSTInformationSplyzo => _pick(
      'Start with your verified business and GST information. Only Splyzo operations can approve a supplier.',
      'अपने जांचे व्यापार और GST जानकारी से शुरू करें। सिर्फ Splyzo टीम दुकानदार मंज़ूर कर सकती है।',
      'Apne check kiye vyapaar aur GST jaankari se shuru karein. Sirf Splyzo team dukaan-daar manzoor kar sakti hai.');
  String get startSupplierApplication => _pick('Start supplier application',
      'दुकानदार अर्ज़ी शुरू करें', 'Dukaan-daar arzi shuru karein');
  String get applicationAwaitingReviewOpenTrackProgress => _pick(
      'An application is awaiting review. Open it to track progress. The backend prevents another pending application for this owner.',
      'एक अर्ज़ी जांच का इंतज़ार कर रही है। प्रगति देखने के लिए उसे खोलें। सर्वर इस मालिक के लिए दूसरी बाकी अर्ज़ी रोकता है।',
      'Ek arzi check ka intezaar kar rahi hai. Pragati dekhne ke liye use kholein. Server is malik ke liye dusri baaki arzi rokta hai.');
  String get splyzoSUPPLIER =>
      _pick('SPLYZO SUPPLIER', 'SPLYZO दुकानदार', 'SPLYZO dukaan-daar');
  String get buildBusinessConfidence => _pick(
      'Build your business with confidence.',
      'भरोसे से अपना व्यापार बनाएं।',
      'Bharose se apna vyapaar banayein.');
  String get verifiedClerkEmailRequired => _pick(
      'A verified Clerk email is required.',
      'जांचा Clerk ईमेल चाहिए।',
      'Check kiya Clerk email chahiye.');
  String verifiedContactLine(Object? a) => _pick(
      'Verified contact: $a', 'जांचा संपर्क: $a', 'Check kiya sampark: $a');
  String get applicationProgress =>
      _pick('Application progress', 'अर्ज़ी प्रगति', 'Arzi pragati');
  String get applicationReceived =>
      _pick('Application received', 'अर्ज़ी मिल गई', 'Arzi mil gayi');
  String get businessEvidenceReview => _pick(
      'Business evidence review', 'व्यापार सबूत जांच', 'Vyapaar saboot check');
  String get independentApproval =>
      _pick('Independent approval', 'अलग मंज़ूरी', 'Alag manzoori');
  String get verifyActiveSupplierAccess => _pick(
      'Verify active supplier access',
      'चालू दुकानदार एक्सेस जांचें',
      'Chalu dukaan-daar access check karein');
  String get refreshReviewStatus => _pick('Refresh review status',
      'जांच स्थिति फिर देखें', 'Check sthiti phir dekhein');
  String get documentChecklist2 =>
      _pick('Document checklist', 'कागज़ सूची', 'Kagaz list');
  String get actualReviewerDecisionsPrivateMediaObject => _pick(
      'Actual reviewer decisions. Private media object keys are never displayed.',
      'असली जांच फैसले। निजी मीडिया कुंजी कभी नहीं दिखती।',
      'Asli check faisle. Niji media kunji kabhi nahi dikhti.');
  String get uploadPDFJPEGPNGDocumentUp => _pick(
      'Upload a PDF, JPEG or PNG document up to 10 MB. Your documents stay private and are checked by an independent reviewer.',
      '10 MB तक PDF, JPEG या PNG कागज़ अपलोड करें। आपके कागज़ निजी रहते हैं और अलग जांचने वाला जांचता है।',
      '10 MB tak PDF, JPEG ya PNG kagaz upload karein. Aapke kagaz niji rahte hain aur alag check karne wala check karta hai.');
  String reviewerFeedbackLine(Object? a) => _pick('Reviewer feedback: $a',
      'जांचने वाले की राय: $a', 'Check karne wale ki raay: $a');
  String stepLine(Object? a) =>
      _pick('Step $a of 4', '4 में से कदम $a', '4 mein se kadam $a');
  String get registeredLegalName =>
      _pick('Registered legal name', 'दर्ज कानूनी नाम', 'Darj kanooni naam');
  String get supplierDisplayName => _pick('Supplier display name',
      'दुकानदार दिखने वाला नाम', 'Dukaan-daar dikhne wala naam');
  String get nameCustomersSee => _pick(
      'This is the name customers will see.',
      'यह वह नाम है जो ग्राहक देखेंगे।',
      'Ye wah naam hai jo customer dekhenge.');
  String get verifiedEmail =>
      _pick('Your verified email', 'आपका जांचा ईमेल', 'Aapka check kiya email');
  String get verifiedEmailRequired => _pick('A verified email is required',
      'जांचा ईमेल चाहिए', 'Check kiya email chahiye');
  String get gstRegistration => _pick(
      'GST registration', 'GST रजिस्ट्रेशन', 'GST registration (panjeekaran)');
  String get regularGST => _pick('Regular GST', 'आम GST', 'Aam GST');
  String get compositionScheme =>
      _pick('Composition scheme', 'कंपोज़िशन योजना', 'Composition yojna');
  String get registeredGST => _pick('Not registered for GST',
      'GST के लिए दर्ज नहीं', 'GST ke liye darj nahi');
  String get characterGSTIN => _pick(
      '15-character GSTIN', '15 अक्षरों का GSTIN', '15 aksharon ka GSTIN');
  String get mobileNumber3 =>
      _pick('Mobile number *', 'मोबाइल नंबर *', 'Mobile number (nambar) *');
  String get enterDigitIndianMobileNumber => _pick(
      'Enter your 10-digit Indian mobile number.',
      'अपना 10 अंकों का भारतीय मोबाइल नंबर डालें।',
      'Apna 10 ankon ka Bharatiya mobile number daalein.');
  String get billingAddressLine =>
      _pick('Billing address line 1', 'बिल पता लाइन 1', 'Bill pata line 1');
  String get digitPIN =>
      _pick('6-digit PIN', '6 अंकों का PIN', '6 ankon ka PIN');
  String get registeredName =>
      _pick('Registered name', 'दर्ज नाम', 'Darj naam');
  String get displayName =>
      _pick('Display name', 'दिखने वाला नाम', 'Dikhne wala naam');
  String get verifiedEmail2 =>
      _pick('Verified email', 'जांचा ईमेल', 'Check kiya email');
  String get mobileNumber4 =>
      _pick('Mobile number', 'मोबाइल नंबर', 'Mobile number (nambar)');
  String get billingCityPIN =>
      _pick('Billing city & PIN', 'बिल शहर और PIN', 'Bill sheher aur PIN');
  String get submitApplication =>
      _pick('Submit application', 'अर्ज़ी जमा करें', 'Arzi jama karein');
  String get reasonLeastCharacters => _pick('Reason (at least 12 characters)',
      'कारण (कम से कम 12 अक्षर)', 'Kaaran (kam se kam 12 akshar)');
  String get orderMaterialsRecordedTerms => _pick(
      'Order materials and recorded terms',
      'ऑर्डर सामान और दर्ज शर्तें',
      'Order samaan aur darj shartein');
  String purchaseOrderLine(Object? a) =>
      _pick('Purchase order: $a', 'खरीद ऑर्डर: $a', 'Kharid order: $a');
  String siteAccessLine(Object? a) =>
      _pick('Site access: $a', 'साइट पहुंच: $a', 'Site pahunch: $a');
  String get termsOriginalOrderSnapshotsCurrentCatalog => _pick(
      'Terms are the original order snapshots, not current catalog policies.',
      'शर्तें मूल ऑर्डर स्नैपशॉट हैं, मौजूदा कैटलॉग नियम नहीं।',
      'Shartein mool order snapshot hain, maujuda catalog niyam nahi.');
  String recordedUnitPriceLine(Object? a) => _pick('Recorded unit price: $a',
      'दर्ज प्रति इकाई रेट: $a', 'Darj prati ikai rate: $a');
  String get dailyDealApplied =>
      _pick('Daily deal applied', 'रोज़ डील लागू', 'Roz deal lagu');
  String recordedDiscountLine(Object? a) =>
      _pick('Recorded discount: $a', 'दर्ज छूट: $a', 'Darj chhoot: $a');
  String lineTotalLine(Object? a) =>
      _pick('Line total: $a', 'लाइन कुल: $a', 'Line kul: $a');
  String get returnTermsRecordedVerifySupport => _pick(
      'Return terms not recorded — verify with support.',
      'वापसी नियम दर्ज नहीं — मदद टीम से जांचें।',
      'Wapsi niyam darj nahi — madad team se check karein.');
  String versionLine(Object? a, Object? b) =>
      _pick('$a · Version $b', '$a · वर्शन $b', '$a · Version (varshan) $b');
  String returnsExchangesLine(Object? a, Object? b) => _pick(
      'Returns: $a · Exchanges: $b',
      'वापसी: $a · बदलना: $b',
      'Wapsi: $a · Badalna: $b');
  String get allowed => _pick('Allowed', 'मंज़ूर', 'Manzoor');
  String get allowed2 => _pick('Not allowed', 'मंज़ूर नहीं', 'Manzoor nahi');
  String conditionsLine(Object? a) =>
      _pick('Conditions: $a', 'शर्तें: $a', 'Shartein: $a');
  String exclusionsLine(Object? a) =>
      _pick('Exclusions: $a', 'छूट वाले मामले: $a', 'Chhoot wale maamle: $a');
  String supportLine(Object? a) => _pick('Support: $a', 'मदद: $a', 'Madad: $a');
  String get ordersUnavailable =>
      _pick('Orders unavailable', 'ऑर्डर उपलब्ध नहीं', 'Order uplabdh nahi');
  String get retryOrders =>
      _pick('Retry orders', 'ऑर्डर फिर देखें', 'Order phir dekhein');
  String get checkPaymentAvailableStockAcceptingOrder => _pick(
      'Check payment and available stock before accepting an order.',
      'ऑर्डर मानने से पहले पेमेंट और उपलब्ध स्टॉक जांचें।',
      'Order maan-ne se pehle payment aur uplabdh stock check karein.');
  String get ordersView => _pick('No orders in this view',
      'इस दृश्य में कोई ऑर्डर नहीं', 'Is drishya mein koi order nahi');
  String get pullRefreshOrderList => _pick(
      'Pull to refresh your order list.',
      'अपनी ऑर्डर सूची फिर देखने के लिए खींचें।',
      'Apni order list phir dekhne ke liye kheenchein.');
  String supplierTotalLine(Object? a) =>
      _pick('Supplier total: $a', 'दुकानदार कुल: $a', 'Dukaan-daar kul: $a');
  String additionalMaterialLinesLine(Object? a) => _pick(
      '+ $a additional material lines',
      '+ $a और सामान लाइन',
      '+ $a aur samaan line');
  String get viewOrderDetails => _pick(
      'View order details', 'ऑर्डर जानकारी देखें', 'Order jaankari dekhein');
  String get includesSpecialOffer => _pick(
      'Includes a special offer', 'खास ऑफर शामिल है', 'Khaas offer shamil hai');
  String get viewOrdersButCannotMakeChanges => _pick(
      'You can view orders, but cannot make changes.',
      'आप ऑर्डर देख सकते हैं, लेकिन बदलाव नहीं कर सकते।',
      'Aap order dekh sakte hain, lekin badlav nahi kar sakte.');
  String get shipments => _pick('Shipments', 'शिपमेंट', 'Shipment');
  String get loadMoreOrders =>
      _pick('Load more orders', 'और ऑर्डर लोड करें', 'Aur order load karein');
  String get moreOrdersAvailableCountsAboveLower => _pick(
      'More orders are available. Counts above are a lower bound until every page is loaded.',
      'और ऑर्डर उपलब्ध हैं। हर पेज लोड होने तक ऊपर गिनती कम से कम है।',
      'Aur order uplabdh hain. Har page load hone tak upar ginti kam se kam hai.');
  String get freightTariff => _pick('Freight tariff', 'भाड़ा दर', 'Bhaada dar');
  String get rfqAccessRestricted => _pick(
      'RFQ access restricted', 'RFQ एक्सेस सीमित है', 'RFQ access seemit hai');
  String get currentOWNERMANAGERCATALOGSupplierRole => _pick(
      'A current OWNER, MANAGER or CATALOG supplier role is required to read invited RFQs and submit quotes.',
      'बुलाई RFQ पढ़ने और कोटेशन भेजने के लिए मौजूदा दुकान मालिक, मैनेजर या प्रोडक्ट टीम भूमिका चाहिए।',
      'Bulayi RFQ padhne aur quotation bhejne ke liye maujuda dukaan malik, manager ya product team bhoomika chahiye.');
  String get invitationsUnavailable => _pick(
      'Invitations unavailable', 'बुलावे उपलब्ध नहीं', 'Bulaave uplabdh nahi');
  String get retryInvitations =>
      _pick('Retry invitations', 'बुलावे फिर देखें', 'Bulaave phir dekhein');
  String priceRequestsLine(Object? a, Object? b) =>
      _pick('$a$b price requests', '$a$b रेट मांगें', '$a$b rate maangein');
  String get sendPriceEveryRequestedProductQuote => _pick(
      'Send a price for every requested product. A quote is not a paid order.',
      'हर मांगे प्रोडक्ट के लिए रेट भेजें। कोटेशन पेमेंट वाला ऑर्डर नहीं है।',
      'Har maange product ke liye rate bhejein. Quotation payment wala order nahi hai.');
  String get customerPriceRequests => _pick(
      'Customer price requests', 'ग्राहक रेट मांगें', 'Customer rate maangein');
  String get chooseRequestSendPrice => _pick(
      'Choose a request to send your price.',
      'अपना रेट भेजने के लिए मांग चुनें।',
      'Apna rate bhejne ke liye maang chunein.');
  String get openInvitations => _pick(
      'No open invitations', 'कोई खुला बुलावा नहीं', 'Koi khula bulaava nahi');
  String get customerRequestsPricesAppearHere => _pick(
      'Customer requests for prices will appear here.',
      'रेट के लिए ग्राहक मांग यहां दिखेगी।',
      'Rate ke liye customer maang yahan dikhegi.');
  String get open => _pick('OPEN', 'खुला है', 'Khula hai');
  String materialLinesLine(Object? a) =>
      _pick('$a material lines', '$a सामान लाइन', '$a samaan line');
  String responseDueLine(Object? a) =>
      _pick('Response due: $a', 'जवाब समय: $a', 'Jawab samay: $a');
  String get viewQuote =>
      _pick('View and quote', 'देखें और रेट दें', 'Dekhein aur rate dein');
  String requestLine(Object? a) => _pick('Request $a', 'मांग $a', 'Maang $a');
  String get exactQuantitiesRequestedUnitsMustMatch => _pick(
      'Exact quantities and all requested units must match.',
      'सही मात्रा और सभी मांगी इकाई मिलनी चाहिए।',
      'Sahi matra aur sabhi maangi ikai milni chahiye.');
  String get quoteHistoryUnavailable => _pick('Quote history unavailable',
      'कोटेशन इतिहास उपलब्ध नहीं', 'Quotation itihaas uplabdh nahi');
  String get cannotVerifyCurrentRevisionsQuoteSent => _pick(
      'Cannot verify current revisions. No quote can be sent until the server responds.',
      'मौजूदा बदलाव जांचे नहीं जा सकते। सर्वर जवाब देने तक कोई कोटेशन नहीं भेजा जा सकता।',
      'Maujuda badlav check nahi ho sakte. Server jawab dene tak koi quotation nahi bheja ja sakta.');
  String deliverySitePINLine(Object? a, Object? b) => _pick(
      'Delivery site: $a • PIN $b',
      'डिलीवरी जगह: $a • PIN $b',
      'Delivery jagah: $a • PIN $b');
  String siteNotesLine(Object? a) =>
      _pick('Site notes: $a', 'साइट नोट: $a', 'Site note: $a');
  String customerNotesLine(Object? a) =>
      _pick('Customer notes: $a', 'ग्राहक नोट: $a', 'Customer note: $a');
  String get previousQuotes =>
      _pick('Previous quotes', 'पिछले कोटेशन', 'Pichhle quotation');
  String get customerAwardPaymentOrderFulfillment => _pick(
      'A customer award is not payment or order fulfillment.',
      'ग्राहक चुनना पेमेंट या ऑर्डर पूरा करना नहीं है।',
      'Customer chunna payment ya order poora karna nahi hai.');
  String get quotationSubmittedYet => _pick('No quotation submitted yet.',
      'अभी कोई कोटेशन जमा नहीं हुआ।', 'Abhi koi quotation jama nahi hua.');
  String versionLine2(Object? a, Object? b) =>
      _pick('Version $a · $b', 'वर्शन $a · $b', 'Version (varshan) $a · $b');
  String get customerRequestedUpdateLinkEveryMaterial => _pick(
      'Customer requested an update. Link every material to an approved stocked offer and submit a revision.',
      'ग्राहक ने बदलाव मांगा। हर सामान मंज़ूर स्टॉक वाले रेट से जोड़ें और बदलाव जमा करें।',
      'Customer ne badlav manga. Har samaan manzoor stock wale rate se jodein aur badlav jama karein.');
  String quotedTotalProvisionalLine(Object? a) => _pick(
      'Quoted total (provisional): $a',
      'कोटेशन कुल (अस्थायी): $a',
      'Quotation kul (asthayi): $a');
  String includesGSTEstimateDeliveryLine(Object? a, Object? b) => _pick(
      'Includes GST estimate $a and delivery $b',
      'GST अनुमान $a और डिलीवरी $b शामिल है',
      'GST anumaan $a aur delivery $b shamil hai');
  String kmRoadRouteTripSLine(Object? a, Object? b) => _pick(
      '$a km road route • $b trip(s)',
      '$a km सड़क रास्ता • $b चक्कर',
      '$a km sadak raasta • $b chakkar');
  String cargoKgLine(Object? a) =>
      _pick('Cargo: $a kg', 'सामान: $a kg', 'Samaan: $a kg');
  String cargoMLine(Object? a) =>
      _pick('Cargo: $a m³', 'सामान: $a m³', 'Samaan: $a m³');
  String routeVerifiedSupplierLine(Object? a) => _pick(
      'Route verified by supplier: $a',
      'दुकानदार से जांचा रास्ता: $a',
      'Dukaan-daar se check kiya raasta: $a');
  String get prepareQuotation => _pick(
      'Prepare quotation', 'कोटेशन तैयार करें', 'Quotation taiyaar karein');
  String get reviseQuotation =>
      _pick('Revise quotation', 'कोटेशन बदलें', 'Quotation badlein');
  String get rfqResponseDeadlinePassedNewQuotes => _pick(
      'RFQ response deadline passed. New quotes are disabled.',
      'RFQ जवाब समय खत्म हो गया। नए कोटेशन बंद हैं।',
      'RFQ jawab samay khatam ho gaya. Naye quotation band hain.');
  String get freightTariffsCouldLoadUseAgreed => _pick(
      'Freight tariffs could not load. Use an agreed delivery charge or reopen to retry.',
      'भाड़ा दर लोड नहीं हुई। माना डिलीवरी चार्ज इस्तेमाल करें या फिर कोशिश के लिए खोलें।',
      'Bhaada dar load nahi hui. Maana delivery charge istemal karein ya phir try ke liye kholein.');
  String get supplierQuotation =>
      _pick('Supplier quotation', 'दुकानदार कोटेशन', 'Dukaan-daar quotation');
  String get everyMaterialRequiredFinalTotalsGST => _pick(
      'Every material is required. Final totals and GST are calculated by Splyzo.',
      'हर सामान ज़रूरी है। अंतिम कुल और GST Splyzo हिसाब करता है।',
      'Har samaan zaroori hai. Antim kul aur GST Splyzo hisaab karta hai.');
  String retryLine(Object? a) =>
      _pick('$a Retry', '$a फिर कोशिश करें', '$a phir try karein');
  String get linkMaterialApprovedExactOfferCustomer => _pick(
      'Link each material to an approved exact offer before customer checkout. Unlinked quotations remain provisional until revised.',
      'ग्राहक चेकआउट से पहले हर सामान मंज़ूर सही रेट से जोड़ें। बिना जुड़े कोटेशन बदलाव तक अस्थायी रहते हैं।',
      'Customer checkout se pehle har samaan manzoor sahi rate se jodein. Bina jude quotation badlav tak asthayi rahte hain.');
  String get approvedOfferLinkedProvisional => _pick(
      'No approved offer linked (provisional)',
      'कोई मंज़ूर रेट नहीं जुड़ा (अस्थायी)',
      'Koi manzoor rate nahi juda (asthayi)');
  String get removeOfferLinkProvisional => _pick(
      'Remove offer link (provisional)',
      'रेट लिंक हटाएं (अस्थायी)',
      'Rate link hatayein (asthayi)');
  String get unitPriceExcludingGST => _pick('Unit price excluding GST (₹)',
      'GST बिना प्रति इकाई रेट (₹)', 'GST bina prati ikai rate (₹)');
  String get exactAmountUpDecimals => _pick('Exact amount, up to 4 decimals',
      'सही रकम, 4 दशमलव तक', 'Sahi rakam, 4 dashamlav tak');
  String get gstEstimate =>
      _pick('GST estimate (%)', 'GST अनुमान (%)', 'GST anumaan (%)');
  String get deliveryPricing =>
      _pick('Delivery pricing', 'डिलीवरी रेट', 'Delivery rate');
  String get agreedDeliveryCharge => _pick(
      'Agreed delivery charge', 'माना डिलीवरी चार्ज', 'Maana delivery charge');
  String get verifiedRoadDistanceKm => _pick('Verified road distance (km)',
      'जांची सड़क दूरी (km)', 'Check ki sadak doori (km)');
  String get depotSiteUsingActualRoadRoute => _pick(
      'Depot to site, using the actual road route',
      'डिपो से साइट, असली सड़क रास्ते से',
      'Depot se site, asli sadak raaste se');
  String get distanceSource =>
      _pick('Distance source', 'दूरी स्रोत', 'Doori srot');
  String get exampleRouteCheckDateDepotSite => _pick(
      'For example, route check date and depot/site details',
      'उदाहरण, रास्ता जांच तारीख और डिपो/साइट जानकारी',
      'Udaharan, raasta check tareekh aur depot/site jaankari');
  String get splyzoCalculatesFreightUsingCatalogLoad => _pick(
      'Splyzo calculates freight using catalog load conversions and vehicle capacity. Review the saved quote before sharing it.',
      'Splyzo कैटलॉग लोड बदलाव और गाड़ी क्षमता से भाड़ा हिसाब करता है। साझा करने से पहले सेव कोटेशन जांचें।',
      'Splyzo catalog load badlav aur gaadi kshamata se bhaada hisaab karta hai. Sajha karne se pehle save quotation check karein.');
  String get deliveryCharge => _pick('Delivery charge (₹)', 'डिलीवरी चार्ज (₹)',
      'Delivery charge (shulk) (₹)');
  String get deliveryTermsOptional => _pick('Delivery terms (optional)',
      'डिलीवरी शर्तें (वैकल्पिक)', 'Delivery shartein (optional)');
  String get refreshQuoteHistoryFirst => _pick('Refresh quote history first',
      'पहले कोटेशन इतिहास फिर देखें', 'Pehle quotation itihaas phir dekhein');
  String get submitQuotation =>
      _pick('Submit quotation', 'कोटेशन जमा करें', 'Quotation jama karein');
  String get submittingAnotherRevisionReplacesPreviousSubmitted => _pick(
      'Submitting another revision replaces your previous submitted version. Customer award and payment are separate steps.',
      'दूसरा बदलाव जमा करने से पिछला जमा वर्शन बदल जाता है। ग्राहक चुनना और पेमेंट अलग कदम हैं।',
      'Dusra badlav jama karne se pichhla jama version badal jata hai. Customer chunna aur payment alag kadam hain.');
  String get splyzoSupplier =>
      _pick('Splyzo Supplier', 'Splyzo दुकानदार', 'Splyzo dukaan-daar');
  String get staging => _pick('Staging', 'स्टेजिंग', 'Staging (test)');
  String get switchSupplier =>
      _pick('Switch supplier', 'दुकानदार बदलें', 'Dukaan-daar badlein');
  String get supplierWorkspace =>
      _pick('Supplier workspace', 'दुकानदार जगह', 'Dukaan-daar jagah');
  String supplierLine(Object? a) =>
      _pick('Supplier • $a', 'दुकानदार • $a', 'Dukaan-daar • $a');
  String get seeWarehouseBalancesMovementsControlledStock => _pick(
      'See warehouse balances, movements and controlled stock changes.',
      'गोदाम शेष, हलचल और नियंत्रित स्टॉक बदलाव देखें।',
      'Godam shesh, halchal aur niyantrit stock badlav dekhein.');
  String get supplierWorkspace2 => _pick('Your supplier workspace',
      'आपकी दुकानदार जगह', 'Aapki dukaan-daar jagah');
  String get constructionMaterialsManagedConfidence => _pick(
      'Construction materials, managed with confidence.',
      'निर्माण सामान, भरोसे से संभाला।',
      'Nirmaan samaan, bharose se sambhala.');
  String get betterWayRunMaterialBusiness => _pick(
      'A better way to\nrun your material business.',
      'अपना सामान व्यापार\nचलाने का बेहतर तरीका।',
      'Apna samaan vyapaar\nchalane ka behtar tareeka.');
  String get listingsInventoryOrdersFulfillment => _pick(
      'Listings • Inventory • Orders • Fulfillment',
      'लिस्टिंग • स्टॉक • ऑर्डर • डिलीवरी',
      'Listing • Stock • Order • Delivery');
  String get secureAccountAccessComingS02 => _pick('Secure account access',
      'सुरक्षित खाता पहुंच', 'Surakshit khata pahunch');
  String get supplierIdentityVerifiedSplyzo => _pick(
      'Supplier identity verified by Splyzo',
      'Splyzo से जांची दुकानदार पहचान',
      'Splyzo se check ki dukaan-daar pahchan');
  String get accountConnectionRequired => _pick('Account connection required',
      'खाता कनेक्शन चाहिए', 'Khata connection chahiye');
  String get supplierAccessVerified => _pick('Supplier access verified',
      'दुकानदार एक्सेस जांचा गया', 'Dukaan-daar access check hua');
  String get s01DesignFoundationClerkSignLive => _pick(
      'Sign in to see your live supplier dashboard. No sample business figures are displayed.',
      'अपना चालू दुकानदार डैशबोर्ड देखने के लिए लॉगिन करें। कोई नमूना व्यापार आंकड़े नहीं दिखते।',
      'Apna chalu dukaan-daar dashboard dekhne ke liye login karein. Koi namuna vyapaar aankde nahi dikhte.');
  String get activeSupplierMembershipWasCheckedSplyzo => _pick(
      'Your active supplier membership was checked. Your catalog, orders, stock and payments are in the tabs below. No sample business figures are shown.',
      'आपकी चालू दुकानदार सदस्यता Splyzo सर्वर से जांची गई। कैटलॉग, ऑर्डर, स्टॉक और पेमेंट नीचे टैब में हैं; कोई नमूना व्यापार आंकड़े नहीं दिखते।',
      'Aapki chalu dukaan-daar sadasyata Splyzo server se check hui. Catalog, order, stock aur payment neeche tab mein hain; koi namuna vyapaar aankde nahi dikhte.');
  String get secureWorkspace =>
      _pick('Secure workspace', 'सुरक्षित जगह', 'Surakshit jagah');
  String get signApprovedSupplierAccountViewReal => _pick(
      'Sign in with an approved supplier account to view real data.',
      'असली जानकारी देखने के लिए मंज़ूर दुकानदार खाते से लॉगिन करें।',
      'Asli jaankari dekhne ke liye manzoor dukaan-daar khate se login karein.');
  String activeBackendVerifiedMembershipFeatureConnectLine(Object? a) => _pick(
      'You have an active, verified $a membership.',
      'आपकी चालू, जांची $a सदस्यता है।',
      'Aapki chalu, check ki $a sadasyata hai.');
  String get planDelivery => _pick(
      'Plan a delivery', 'डिलीवरी योजना बनाएं', 'Delivery yojna banayein');
  String get chooseWarehouseEnterHowMuchProduct => _pick(
      'Choose a warehouse and enter how much of each product you will send.',
      'गोदाम चुनें और लिखें हर प्रोडक्ट कितना भेजेंगे।',
      'Godam chunein aur likhein har product kitna bhejenge.');
  String get sendWarehouse =>
      _pick('Send from warehouse', 'गोदाम से भेजें', 'Godam se bhejein');
  String orderedLine(Object? a, Object? b) =>
      _pick('Ordered $a $b', 'ऑर्डर किया $a $b', 'Order kiya $a $b');
  String quantityShipLine(Object? a) => _pick(
      'Quantity to ship ($a)', 'भेजने की मात्रा ($a)', 'Bhejne ki matra ($a)');
  String get enterAmountPlanSend => _pick(
      'Enter only the amount you plan to send',
      'सिर्फ भेजने की योजना वाली रकम डालें',
      'Sirf bhejne ki yojna wali rakam daalein');
  String get carrierNameOptional => _pick('Carrier name (optional)',
      'ले जाने वाले का नाम (वैकल्पिक)', 'Le jaane wale ka naam (optional)');
  String get trackingReferenceOptional => _pick('Tracking reference (optional)',
      'ट्रैकिंग नंबर (वैकल्पिक)', 'Tracking number (optional)');
  String get closeCheckDeliveries => _pick('Close and check deliveries',
      'बंद करके डिलीवरी जांचें', 'Band karke delivery check karein');
  String get createDelivery =>
      _pick('Create delivery', 'डिलीवरी बनाएं', 'Delivery banayein');
  String get customerIssuedDigitCode => _pick('Customer-issued 6-digit code',
      'ग्राहक का दिया 6 अंकों का कोड', 'Customer ka diya 6 ankon ka code');
  String get receivedOptional => _pick('Received by (optional)',
      'पाने वाला (वैकल्पिक)', 'Paane wala (optional)');
  String acceptedShippedLine(Object? a, Object? b) => _pick(
      'Accepted: $a (shipped $b)',
      'माना: $a (भेजा $b)',
      'Maana: $a (bheja $b)');
  String get reasonQuantityRejected => _pick('Reason if any quantity rejected',
      'कोई मात्रा मना हो तो कारण', 'Koi matra mana ho to kaaran');
  String get damaged => _pick('Damaged', 'टूटा हुआ', 'Toota hua');
  String get wrongMaterial =>
      _pick('Wrong material', 'गलत सामान', 'Galat samaan');
  String get shortDelivery =>
      _pick('Short delivery', 'कम डिलीवरी', 'Kam delivery');
  String get customerRefused =>
      _pick('Customer refused', 'ग्राहक ने मना किया', 'Customer ne mana kiya');
  String get other => _pick('Other', 'अन्य', 'Annya');
  String get cancellationReasonMinCharacters => _pick(
      'Cancellation reason (min 8 characters)',
      'रद्द कारण (कम से कम 8 अक्षर)',
      'Cancel kaaran (kam se kam 8 akshar)');
  String get shipmentDataUnavailable => _pick('Shipment data unavailable',
      'शिपमेंट जानकारी उपलब्ध नहीं', 'Shipment jaankari uplabdh nahi');
  String get retryShipments =>
      _pick('Retry shipments', 'शिपमेंट फिर देखें', 'Shipment phir dekhein');
  String get orderShipments =>
      _pick('Order shipments', 'ऑर्डर शिपमेंट', 'Order shipment');
  String deliveriesPlannedLine(Object? a) => _pick(
      '$a deliveries planned', '$a डिलीवरी योजना है', '$a delivery yojna hai');
  String get activateWarehouseStockAllocatingShipments => _pick(
      'Activate a warehouse in Stock before allocating shipments.',
      'शिपमेंट रखने से पहले स्टॉक में गोदाम चालू करें।',
      'Shipment rakhne se pehle Stock mein godam chalu karein.');
  String get shipmentReviewRequired => _pick('Shipment review required',
      'शिपमेंट जांच चाहिए', 'Shipment check chahiye');
  String get newShipmentsHoldContactSupportCase => _pick(
      'New shipments are on hold. Contact Support with the case reference below. Existing assigned shipments may continue.',
      'नई शिपमेंट रुकी है। नीचे केस नंबर के साथ मदद टीम से संपर्क करें। मौजूदा सौंपी शिपमेंट जारी रह सकती है।',
      'Nayi shipment ruki hai. Neeche case number ke saath madad team se sampark karein. Maujuda saunpi shipment jaari rah sakti hai.');
  String get shipmentsPlanned => _pick('No shipments planned',
      'कोई शिपमेंट योजना नहीं', 'Koi shipment yojna nahi');
  String get backendConfirmedWarehouseAllocationsAppearHere => _pick(
      'Only backend-confirmed warehouse allocations will appear here.',
      'सिर्फ सर्वर-पक्की गोदाम आवंटन यहां दिखेगी।',
      'Sirf server-pakki godam aavantan yahan dikhegi.');
  String warehouseLine(Object? a) =>
      _pick('Warehouse: $a', 'गोदाम: $a', 'Godam: $a');
  String get unavailable => _pick('Unavailable', 'उपलब्ध नहीं', 'Uplabdh nahi');
  String trackingLine(Object? a) =>
      _pick('Tracking: $a', 'ट्रैकिंग: $a', 'Tracking dekhein: $a');
  String get deliveryHistory =>
      _pick('Delivery history', 'डिलीवरी इतिहास', 'Delivery itihaas');
  String get showFewerDeliveryEvents => _pick('Show fewer delivery events',
      'कम डिलीवरी घटना दिखाएं', 'Kam delivery ghatna dikhayein');
  String showDeliveryEventsLine(Object? a) => _pick(
      'Show all $a delivery events',
      'सभी $a डिलीवरी घटना दिखाएं',
      'Sabhi $a delivery ghatna dikhayein');
  String get confirmPacked =>
      _pick('Confirm packed', 'पैक पक्का करें', 'Pack pakka karein');
  String get confirmDispatch =>
      _pick('Confirm dispatch', 'भेजना पक्का करें', 'Bhejna pakka karein');
  String get outDelivery => _pick(
      'Out for delivery', 'डिलीवरी के लिए निकला', 'Delivery ke liye nikla');
  String get cancelShipment2 =>
      _pick('Cancel shipment', 'शिपमेंट रद्द करें', 'Shipment cancel karein');
  String get confirmDeliveryOTP => _pick('Confirm delivery with OTP',
      'OTP से डिलीवरी पक्की करें', 'OTP se delivery pakki karein');
  String get replacementCancelledContactSupportNextSteps => _pick(
      'Replacement cancelled. Contact Support for next steps.',
      'बदली रद्द हो गई। अगले कदम के लिए मदद टीम से संपर्क करें।',
      'Badli cancel ho gayi. Agale kadam ke liye madad team se sampark karein.');
  String get authorizedReplacementFollowCurrentShipmentStatus => _pick(
      'Authorized replacement. Follow the current shipment status and available actions.',
      'मंज़ूर बदली। मौजूदा शिपमेंट स्थिति और उपलब्ध काम देखें।',
      'Manzoor badli. Maujuda shipment sthiti aur uplabdh kaam dekhein.');
  String get deliveryConfirmed => _pick(
      'Delivery confirmed.', 'डिलीवरी पक्की हो गई।', 'Delivery pakki ho gayi.');
  String get deliveryExceptionRequiresIndependentAdminApproval => _pick(
      'Delivery exception requires independent admin approval. No supplier bypass is offered.',
      'डिलीवरी अपवाद के लिए अलग एडमिन मंज़ूरी चाहिए। कोई दुकानदार बायपास नहीं दिया जाता।',
      'Delivery apvaad ke liye alag admin manzoori chahiye. Koi dukaan-daar bypass nahi diya jata.');
  String get showingMostShipmentsOrder => _pick(
      'Showing at most 100 shipments for this order.',
      'इस ऑर्डर के लिए ज़्यादा से ज़्यादा 100 शिपमेंट दिख रहे हैं।',
      'Is order ke liye zyada se zyada 100 shipment dikh rahe hain.');
  String get secureSignCouldConnectCheckInternet => _pick(
      'Secure sign-in could not connect. Check your internet and retry.',
      'सुरक्षित लॉगिन जुड़ नहीं सका। इंटरनेट जांचकर फिर कोशिश करें।',
      'Surakshit login jud nahi saka. Internet check karke phir try karein.');
  String get secureSignUnavailable => _pick('Secure sign-in is unavailable.',
      'सुरक्षित लॉगिन उपलब्ध नहीं है।', 'Surakshit login uplabdh nahi hai.');
  String get splyzoCouldVerifyAccessCheckConnection => _pick(
      'Splyzo could not verify access. Check the connection and your account permissions, then retry.',
      'Splyzo एक्सेस जांच नहीं सका। कनेक्शन और खाता अनुमति जांचकर फिर कोशिश करें।',
      'Splyzo access check nahi saka. Connection aur khata anumati check karke phir try karein.');
  String get clerkTestAuthenticationPreview => _pick(
      'Clerk test authentication preview',
      'Clerk टेस्ट लॉगिन झलक',
      'Clerk test login jhalak');
  String get secureSplyzoAccount => _pick('Secure Splyzo account',
      'सुरक्षित Splyzo खाता', 'Surakshit Splyzo khata');
  String get testSignPhoneStagingBackendConfigured => _pick(
      'Test sign-in on this phone. A staging backend is not configured, so shopping, store operations and deliveries are unavailable in this preview.',
      'इस फोन पर टेस्ट लॉगिन। स्टेजिंग सर्वर नहीं बना है, इसलिए इस झलक में खरीद, दुकान काम और डिलीवरी उपलब्ध नहीं है।',
      'Is phone par test login. Staging server nahi bana hai, isliye is jhalak mein kharid, dukaan kaam aur delivery uplabdh nahi hai.');
  String get signCreateAccountStoreDeliveryAccess => _pick(
      'Sign in or create an account. Store and delivery access require separate Splyzo approval.',
      'लॉगिन करें या खाता बनाएं। दुकान और डिलीवरी पहुंच के लिए अलग Splyzo मंज़ूरी चाहिए।',
      'Login karein ya khata banayein. Dukaan aur delivery pahunch ke liye alag Splyzo manzoori chahiye.');
  String get clerkDevelopmentInstanceBackendUnconfigured => _pick(
      'Clerk: development instance • Backend: unconfigured • Test signing • Firebase push: unconfigured',
      'Clerk: विकास उदाहरण • सर्वर: नहीं बना • टेस्ट साइनिंग • Firebase पुश: नहीं बना',
      'Clerk: vikas udaharan • Server: nahi bana • Test signing • Firebase push: nahi bana');
  String get rotateExposedClerkSecretTestingUse => _pick(
      'Rotate the exposed Clerk secret before testing. Use only synthetic test accounts.',
      'टेस्ट से पहले खुला Clerk सीक्रेट बदलें। सिर्फ नकली टेस्ट खाते इस्तेमाल करें।',
      'Test se pehle khula Clerk secret badlein. Sirf nakli test khate istemal karein.');
  String signedClerkLine(Object? a) => _pick(
      'Signed in with Clerk$a', 'Clerk से लॉगिन है$a', 'Clerk se login hai$a');
  String get signed =>
      _pick('Not signed in', 'लॉगिन नहीं है', 'Login nahi hai');
  String get pleaseWait =>
      _pick('Please wait…', 'कृपया इंतज़ार करें…', 'Kripya intezaar karein…');
  String get continueClerk => _pick(
      'Continue with Clerk', 'Clerk से जारी रखें', 'Clerk se jaari rakhein');
  String get createAccount3 =>
      _pick('Create an account', 'खाता बनाएं', 'Khata banayein');
  String get signRecoverPassword => _pick('Sign in or recover password',
      'लॉगिन करें या पासवर्ड वापस लें', 'Login karein ya password wapas lein');
  String get verifySplyzoAccess => _pick('Verify Splyzo access',
      'Splyzo एक्सेस जांचें', 'Splyzo access check karein');
  String get applyPartnerApproval => _pick(
      'Apply for partner approval',
      'पार्टनर मंज़ूरी के लिए अर्ज़ी दें',
      'Partner manzoori ke liye arzi dein');
  String get signedOut =>
      _pick('Signed out.', 'लॉग आउट हो गया।', 'Log out ho gaya.');
  String get signedOutPhoneRemoteSignOut => _pick(
      'Signed out on this phone. Remote sign-out could not be confirmed; check your Clerk account sessions when online.',
      'इस फोन पर लॉग आउट हो गया। दूर लॉग आउट पक्का नहीं हो सका; ऑनलाइन होने पर अपने Clerk खाता सेशन जांचें।',
      'Is phone par log out ho gaya. Door log out pakka nahi ho saka; online hone par apne Clerk khata session check karein.');
  String get avatarPlaceholder =>
      _pick('Avatar placeholder', 'अवतार जगह', 'Avatar jagah');
  String get productImage =>
      _pick('Product image', 'प्रोडक्ट तस्वीर', 'Product tasveer');
  String get confirmed => _pick('Confirmed', 'पक्का हो गया', 'Pakka ho gaya');
  String get describeWhatNeedHelp => _pick('Describe what you need help with.',
      'बताइए आपको किसमें मदद चाहिए।', 'Bataiye aapko kismein madad chahiye.');
  String get helpRequests =>
      _pick('Help and requests', 'मदद और मांगें', 'Madad aur maangein');
  String get sendRequestSupportTeam => _pick(
      'Send a request to the support team.',
      'मदद टीम को मांग भेजें।',
      'Madad team ko maang bhejein.');
  String helpOrderLine(Object? a) =>
      _pick('Help with order #$a', 'ऑर्डर #$a में मदद', 'Order #$a mein madad');
  String get whatNeedHelp => _pick('What do you need help with?',
      'आपको किसमें मदद चाहिए?', 'Aapko kismein madad chahiye?');
  String get describeProblem =>
      _pick('Describe the problem', 'समस्या बताइए', 'Samasya bataiye');
  String get requestsYet =>
      _pick('No requests yet.', 'अभी कोई मांग नहीं।', 'Abhi koi maang nahi.');
  String get loadOlderRequests => _pick('Load older requests',
      'पुरानी मांगें लोड करें', 'Purani maangein load karein');
  String get requestUpdates =>
      _pick('Request updates', 'मांग अपडेट', 'Maang update');
  String get supportTeam => _pick('Support team', 'मदद टीम', 'Madad team');
  String get you => _pick('You', 'आप', 'Aap');
  String get loadOlderReplies => _pick(
      'Load older replies', 'पुराने जवाब लोड करें', 'Purane jawab load karein');
  String get replySupport =>
      _pick('Reply to support', 'मदद को जवाब दें', 'Madad ko jawab dein');

  // Neo PR144 round-3 language sweep: strings that previously leaked
  // as raw English literals outside the catalog.
  String get pleaseCheckAppConfiguration => _pick(
      'Please check the app configuration.',
      'ऐप की सेटिंग जांचें।',
      'App ki setting check karein.');
  String get constructionMaterials =>
      _pick('Construction materials', 'निर्माण सामग्री', 'Nirmaan samagri');
  String get announcement => _pick('Announcement', 'घोषणा', 'Ghoshna');
  String get registration => _pick('registration', 'पंजीकरण', 'panjeekaran');
  String get andWord => _pick(' and ', ' और ', ' aur ');
  String get requiredQuantity =>
      _pick('Required quantity', 'कितनी मात्रा चाहिए', 'Kitni matra chahiye');
  String get chooseHowSellMaterial => _pick(
      'Choose how you sell this material.',
      'चुनें कि आप यह सामग्री कैसे बेचते हैं।',
      'Chunein ki aap ye samagri kaise bechte hain.');
  String get chooseOpeningTime => _pick('Choose opening time (IST)',
      'खुलने का समय चुनें (IST)', 'Khulne ka samay chunein (IST)');
  String get chooseClosingTime => _pick(
      'Choose closing time (midnight means end of day)',
      'बंद होने का समय चुनें (आधी रात मतलब दिन का अंत)',
      'Band hone ka samay chunein (aadhi raat matlab din ka ant)');
  String get chooseClosedDay => _pick(
      'Choose a day the shop is closed',
      'वह दिन चुनें जब दुकान बंद रहती है',
      'Woh din chunein jab dukaan band rehti hai');
  String get chooseDate =>
      _pick('Choose date', 'तारीख चुनें', 'Tareekh chunein');
  String get holidayClosures =>
      _pick('Holiday closures', 'छुट्टी के दिन', 'Chhutti ke din');
  String get maximumServiceableQuantity => _pick(
      'Maximum serviceable quantity',
      'ज़्यादा से ज़्यादा कितनी मात्रा दे सकते हैं',
      'Zyada se zyada kitni matra de sakte hain');
  String get dispatchMinimumMinutes => _pick('Dispatch minimum minutes',
      'भेजने में कम से कम मिनट', 'Bhejne mein kam se kam minute');
  String get dispatchMaximumMinutes => _pick('Dispatch maximum minutes',
      'भेजने में ज़्यादा से ज़्यादा मिनट', 'Bhejne mein zyada se zyada minute');
  String get transitMinimumMinutes => _pick('Transit minimum minutes',
      'रास्ते में कम से कम मिनट', 'Raaste mein kam se kam minute');
  String get transitMaximumMinutes => _pick(
      'Transit maximum minutes',
      'रास्ते में ज़्यादा से ज़्यादा मिनट',
      'Raaste mein zyada se zyada minute');
  String get cannotConfirmCoverage => _pick(
      'Cannot confirm coverage. Close and refresh before retrying.',
      'कवरेज पक्का नहीं हो रहा। बंद करके फिर खोलें, फिर कोशिश करें।',
      'Coverage pakka nahi ho raha. Band karke phir kholein, phir try karein.');
  String get cannotConfirmRate => _pick(
      'Cannot confirm the rate. Close and refresh before retrying.',
      'रेट पक्का नहीं हो रहा। बंद करके फिर खोलें, फिर कोशिश करें।',
      'Rate pakka nahi ho raha. Band karke phir kholein, phir try karein.');
  String get vehicleClass =>
      _pick('Vehicle class', 'गाड़ी की किस्म', 'Gaadi ki kism');
  String get baseChargePerTrip => _pick('Base charge per trip (₹)',
      'हर चक्कर का मूल चार्ज (₹)', 'Har chakkar ka mool charge (₹)');
  String get handlingPerTrip => _pick(
      'Handling per trip (₹)',
      'हर चक्कर की लोडिंग-अनलोडिंग (₹)',
      'Har chakkar ki loading-unloading (₹)');
  String get chargePerVehicleKm => _pick('Charge per vehicle km (₹)',
      'गाड़ी के हर km का चार्ज (₹)', 'Gaadi ke har km ka charge (₹)');
  String get chargePerTonneKm => _pick('Charge per tonne km (₹)',
      'हर टन-km का चार्ज (₹)', 'Har tonne-km ka charge (₹)');
  String get chargePerCubicMeterKm => _pick('Charge per m³ km (₹)',
      'हर m³-km का चार्ज (₹)', 'Har m³-km ka charge (₹)');
  String get vehicleCapacityKg => _pick(
      'Vehicle capacity (kg, if applicable)',
      'गाड़ी की क्षमता (kg, अगर लागू हो)',
      'Gaadi ki kshamata (kg, agar lagu ho)');
  String get vehicleCapacityCubicMeter => _pick(
      'Vehicle capacity (m³, if applicable)',
      'गाड़ी की क्षमता (m³, अगर लागू हो)',
      'Gaadi ki kshamata (m³, agar lagu ho)');
  String get financeInvoices => _pick('Invoices', 'बिल', 'Bill');
  String get financeReturns => _pick('Returns', 'वापसी', 'Wapasi');
  String get statements => _pick('Statements', 'हिसाब विवरण', 'Hisaab vivaran');
  String get invoicesAndCredit =>
      _pick('Invoices & credit', 'बिल और क्रेडिट', 'Bill aur credit');
  String get verifiedDeliveredShipmentRequiredCod => _pick(
      'A verified delivered shipment is required to record COD.',
      'COD लिखने के लिए जांची हुई डिलीवर शिपमेंट चाहिए।',
      'COD likhne ke liye jaanchi hui deliver shipment chahiye.');
  String get codRecordedUnverified => _pick(
      'COD recorded as unverified. Await independent finance review.',
      'COD बिना जांच के लिखा गया। अलग वित्त जांच का इंतज़ार करें।',
      'COD bina jaanch ke likha gaya. Alag finance jaanch ka intezaar karein.');
  String get warehouseNotSaved => _pick(
      'Warehouse not saved. Check the code and permissions.',
      'गोदाम सेव नहीं हुआ। कोड और अनुमति जांचें।',
      'Godam save nahi hua. Code aur anumati check karein.');
  String get stockEntryUnconfirmedRetry => _pick(
      'We could not confirm whether this entry was saved. Retry the same entry, or check stock history before making another change.',
      'यह एंट्री सेव हुई या नहीं, पक्का नहीं हो पाया। वही एंट्री फिर भेजें, या दूसरा बदलाव करने से पहले स्टॉक इतिहास जांचें।',
      'Ye entry save hui ya nahi, pakka nahi ho paya. Wahi entry phir bhejein, ya doosra badlav karne se pehle stock history check karein.');
  String get stockEntryUnconfirmedClose => _pick(
      'This entry could not be confirmed. Close and refresh your stock before trying again.',
      'यह एंट्री पक्की नहीं हो पाई। बंद करके स्टॉक फिर देखें, फिर कोशिश करें।',
      'Ye entry pakki nahi ho payi. Band karke stock phir dekhein, phir try karein.');
  String get enterReason =>
      _pick('Enter a reason.', 'कारण लिखें।', 'Kaaran likhein.');
  String get yourBusiness =>
      _pick('Your business', 'आपका व्यवसाय', 'Aapka vyavsaay');
  String get gstAndContact =>
      _pick('GST & contact', 'GST और संपर्क', 'GST aur sampark');
  String get billingAddress =>
      _pick('Billing address', 'बिल का पता', 'Bill ka pata');
  String get reviewAndSubmit =>
      _pick('Review & submit', 'जांचें और भेजें', 'Check karein aur bhejein');
  String get enterShopBusinessName => _pick(
      'Enter your shop or business name.',
      'अपनी दुकान या व्यवसाय का नाम लिखें।',
      'Apni dukaan ya vyavsaay ka naam likhein.');
  String get tellBusinessRegisteredGst => _pick(
      'Tell us how your business is registered for GST.',
      'बताएं कि आपका व्यवसाय GST में कैसे पंजीकृत है।',
      'Batayein ki aapka vyavsaay GST mein kaise registered hai.');
  String get enterBillingAddress => _pick(
      'Enter the address used for your business bills.',
      'वह पता लिखें जो आपके व्यवसाय के बिल पर आता है।',
      'Woh pata likhein jo aapke vyavsaay ke bill par aata hai.');
  String get checkDetailsBeforeSending => _pick(
      'Check your details before sending your application.',
      'आवेदन भेजने से पहले अपनी जानकारी जांच लें।',
      'Application bhejne se pehle apni jaankari check lein.');

  String quantityInUnitLine(Object? a) =>
      _pick('Quantity in $a', 'मात्रा $a में', 'Matra $a mein');
  String documentVersionLine(Object? a) =>
      _pick('Version $a', 'वर्ज़न $a', 'Version number $a');
  String updatedLine(Object? a) =>
      _pick('Updated $a', '$a को अपडेट हुआ', '$a ko update hua');
  String sitesCountLine(Object? a) => _pick('$a sites', '$a जगह', '$a jagah');
  String ratingStarsLine(Object? a) =>
      _pick('$a stars', '$a सितारे', '$a sitaare');
  String cartItemsSuppliersLine(int items, int suppliers) => _pick(
      '$items ${items == 1 ? 'item' : 'items'} · '
          '$suppliers ${suppliers == 1 ? 'supplier' : 'suppliers'}',
      '$items सामान · $suppliers दुकानदार',
      '$items samaan · $suppliers dukaan-daar');
  String currentlyInCartLine(Object? a, Object? b) => _pick(
      'Currently in cart: $a $b. Enter the new total, not an additional amount.',
      'अभी कार्ट में: $a $b। नई कुल मात्रा लिखें, अतिरिक्त नहीं।',
      'Abhi cart mein: $a $b. Nayi kul matra likhein, extra nahi.');
  String unavailableLine(Object? a) =>
      _pick('$a unavailable', '$a उपलब्ध नहीं है', '$a uplabdh nahi hai');
  String fromTierLine(Object? a, Object? b) =>
      _pick('From $a $b', '$a $b से शुरू', '$a $b se shuru');
  String productsCountLine(Object? a) =>
      _pick('$a products', '$a प्रोडक्ट', '$a product');
  String approvedCountLine(Object? a, Object? b) =>
      _pick('$a$b approved', '$a$b मंज़ूर', '$a$b manzoor');
  String draftsCountLine(Object? a, Object? b) =>
      _pick('$a$b drafts', '$a$b अधूरे', '$a$b adhoore');
  String warehousesCountLine(Object? a) =>
      _pick('$a warehouses', '$a गोदाम', '$a godam');
  String documentIssuedLine(Object? a) => _pick('Document $a issued by Splyzo.',
      'दस्तावेज़ $a Splyzo ने जारी किया।', 'Document $a Splyzo ne jaari kiya.');
  String gstCreditNoteIssuedLine(Object? a) => _pick(
      'GST credit note $a issued; refund not processed.',
      'GST क्रेडिट नोट $a जारी हुआ; रिफंड नहीं हुआ।',
      'GST credit note $a jaari hua; refund nahi hua.');
  String avatarLine(Object? a) =>
      _pick('$a avatar', '$a अवतार', '$a ka avatar');

  /// Weekday name for [index] 0 = Monday .. 6 = Sunday.
  String weekdayName(int index) => switch (index) {
        0 => _pick('Monday', 'सोमवार', 'Somvaar'),
        1 => _pick('Tuesday', 'मंगलवार', 'Mangalvaar'),
        2 => _pick('Wednesday', 'बुधवार', 'Budhvaar'),
        3 => _pick('Thursday', 'गुरुवार', 'Guruvaar'),
        4 => _pick('Friday', 'शुक्रवार', 'Shukravaar'),
        5 => _pick('Saturday', 'शनिवार', 'Shanivaar'),
        _ => _pick('Sunday', 'रविवार', 'Ravivaar'),
      };

  /// Avatar display name by stable avatar id. Unknown ids get a
  /// generic localized name, never a raw English fallback.
  String avatarName(String id) => switch (id.trim().toLowerCase()) {
        'garuda' => _pick('Garuda', 'गरुड़', 'Garud'),
        'naga' => _pick('Naga', 'नाग', 'Naag'),
        'makara' => _pick('Makara', 'मकर', 'Makar'),
        'airavata' => _pick('Airavata', 'ऐरावत', 'Airaavat'),
        'nandi' => _pick('Nandi', 'नंदी', 'Nandi ji'),
        'hamsa' => _pick('Hamsa', 'हंस', 'Hans'),
        'sharabha' => _pick('Sharabha', 'शरभ', 'Sharabh'),
        'yali' => _pick('Yali', 'याली', 'Yaali'),
        'kamadhenu' => _pick('Kamadhenu', 'कामधेनु', 'Kamdhenu'),
        'phoenix' => _pick('Phoenix', 'फीनिक्स', 'Phoenix pakshi'),
        'dragon' => _pick('Dragon', 'ड्रैगन', 'Dragon (ajgar)'),
        'unicorn' => _pick('Unicorn', 'यूनिकॉर्न', 'Unicorn ghoda'),
        'griffin' => _pick('Griffin', 'ग्रिफिन', 'Griffin pakshi'),
        'kitsune' => _pick('Kitsune', 'कित्सुने', 'Kitsune lomdi'),
        'pegasus' => _pick('Pegasus', 'पेगासस', 'Pegasus ghoda'),
        _ => _pick('Avatar', 'अवतार', 'Avatar tasveer'),
      };

  /// Sample value of every template/label method, for the completeness
  /// test: Hindi must carry Devanagari and differ from English, and
  /// Hinglish must differ from English, for methods as well as getters.
  String minimumOrderLine2(Object? a, Object? b) => _pick(
      'Minimum order is $a $b.',
      'कम से कम ऑर्डर $a $b है।',
      'Kam se kam order $a $b hai.');
  String maximumOrderLine(Object? a, Object? b) => _pick(
      'Maximum order is $a $b.',
      'ज़्यादा से ज़्यादा ऑर्डर $a $b है।',
      'Zyada se zyada order $a $b hai.');
  String startAddTimeLine(Object? a, Object? b, Object? c) => _pick(
      'Start at $a and add $b $c at a time.',
      '$a से शुरू करें और एक बार में $b $c जोड़ें।',
      '$a se shuru karein aur ek baar mein $b $c jodein.');
  String orderLine4(Object? a) =>
      _pick('Order $a', 'ऑर्डर $a', 'Aapka order $a');
  String availableHereLine2(Object? a) => _pick('Only $a is available here.',
      'यहां केवल $a उपलब्ध है।', 'Yahan keval $a uplabdh hai.');

  String cashDeliveryAvailableOnlyUpToLine(Object? a) => _pick(
      'Cash on delivery is available only up to $a. Pay online for this order.',
      'कैश ऑन डिलीवरी केवल $a तक उपलब्ध है। इस ऑर्डर का ऑनलाइन भुगतान करें।',
      'Cash on delivery keval $a tak uplabdh hai. Is order ka online payment karein.');

  String needsCharactersLine(Object? a, Object? b, Object? c) => _pick(
      '$a needs $b–$c characters.',
      '$a में $b–$c अक्षर चाहिए।',
      '$a mein $b–$c akshar chahiye.');

  List<String> get allMethodValues => [
        quantityInUnitLine('x'),
        documentVersionLine('x'),
        updatedLine('x'),
        sitesCountLine('x'),
        ratingStarsLine('x'),
        cartItemsSuppliersLine(1, 2),
        currentlyInCartLine('x', 'x'),
        unavailableLine('x'),
        fromTierLine('x', 'x'),
        productsCountLine('x'),
        approvedCountLine('x', 'x'),
        draftsCountLine('x', 'x'),
        warehousesCountLine('x'),
        documentIssuedLine('x'),
        gstCreditNoteIssuedLine('x'),
        avatarLine('x'),
        weekdayName(0),
        weekdayName(6),
        avatarName('garuda'),
        avatarName('unknown'),
        supportTopicLabel('Order issue'),
        supportTopicLabel('Something new'),
        needsCharactersLine('x', 'x', 'x'),
        cashDeliveryAvailableOnlyUpToLine('x'),
        minimumOrderLine2('x', 'x'),
        maximumOrderLine('x', 'x'),
        startAddTimeLine('x', 'x', 'x'),
        orderLine4('x'),
        availableHereLine2('x'),
        resultsLine('x'),
        opensLine('x'),
        deliveringLine('x'),
        photoLine('x', 'x'),
        fromLine2('x', 'x'),
        weightKgLine('x'),
        packLine('x', 'x', 'x'),
        fromLine3('x'),
        quantityLine('x'),
        minimumIncrementsLine('x', 'x', 'x'),
        unitLine('x', 'x', 'x'),
        deliverLine('x'),
        regularPriceLine('x'),
        minimumMaximumLine('x', 'x'),
        endsISTLine('x', 'x'),
        supplierMinimumOrderLine('x'),
        requiredLine('x'),
        couldLoadLine('x'),
        loadingLine('x'),
        availableAreaRightNowLine('x'),
        seeLine('x'),
        supplierOrdersLine('x'),
        availableLine('x'),
        supplierOrderLine('x'),
        quotedFreightLine('x'),
        vehicleLine('x'),
        carrierLine('x'),
        trackingReferenceLine('x'),
        acceptedRejectedLine('x', 'x'),
        supportCaseLine('x'),
        unitPriceLine('x'),
        returnQuantityLine('x'),
        reviewSubmittedLine('x'),
        referenceLine('x'),
        processedPaymentProviderLine('x'),
        opensSecureLine('x', 'x'),
        windowDaysLine('x'),
        materialsLine('x', 'x'),
        referenceLine2('x'),
        validUntilLine('x'),
        activeProjectsLine('x'),
        activeSitesLine('x'),
        orderLine('x', 'x'),
        returnLine('x'),
        requestedReceivedItemLine('x', 'x', 'x', 'x'),
        supportNoteLine('x'),
        privateEvidenceItemsFileLine('x'),
        starsLine('x'),
        orderLine2('x'),
        baseLine('x', 'x'),
        minimumOrderLine('x'),
        discountLine('x'),
        photoSpacesAvailableIncludingPhotosReviewLine('x'),
        soldUseAnotherUnitAddNewLine('x'),
        searchCoversFirstProductsShownMoreLine('x'),
        productsLine('x'),
        reviewLine('x', 'x'),
        gallerySlotsAvailableIncludingPendingReviewsLine('x'),
        ordersReviewLine('x'),
        orderLine3('x'),
        materialLineSLine('x'),
        validLine('x'),
        validUntilLine2('x'),
        revisionLine('x', 'x'),
        effectiveLine('x'),
        maximumDispatchMinTransitMinLine('x', 'x', 'x', 'x', 'x', 'x'),
        quoteExpiresLine('x'),
        pinsLine('x', 'x'),
        enableSupplierCoverageLine('x'),
        stopOfferingNewDeliveriesLine('x'),
        activeAreasLine('x'),
        baseDeliveryLine('x'),
        handlingLine('x'),
        freeAboveLine('x'),
        grossCommissionLine('x', 'x'),
        refundAllocationLine('x'),
        transferStatusLine('x'),
        commissionLine('x'),
        offsetLine('x', 'x'),
        bankLine('x'),
        providerStatusLine('x'),
        evidenceLine('x'),
        destinationLine('x'),
        couldLoadLine2('x'),
        taxableLine('x'),
        totalLine('x'),
        supplierHeldLine('x'),
        independentReviewLine('x'),
        enableVerifiedStockOperationsLine('x'),
        deactivateStockWarehouseCannotDispatchedUntilLine('x'),
        movementsLine('x'),
        heldOrdersLine('x'),
        availableLine2('x'),
        availableHereLine('x', 'x'),
        verifiedContactLine('x'),
        reviewerFeedbackLine('x'),
        stepLine('x'),
        purchaseOrderLine('x'),
        siteAccessLine('x'),
        recordedUnitPriceLine('x'),
        recordedDiscountLine('x'),
        lineTotalLine('x'),
        versionLine('x', 'x'),
        returnsExchangesLine('x', 'x'),
        conditionsLine('x'),
        exclusionsLine('x'),
        supportLine('x'),
        supplierTotalLine('x'),
        additionalMaterialLinesLine('x'),
        priceRequestsLine('x', 'x'),
        materialLinesLine('x'),
        responseDueLine('x'),
        requestLine('x'),
        deliverySitePINLine('x', 'x'),
        siteNotesLine('x'),
        customerNotesLine('x'),
        versionLine2('x', 'x'),
        quotedTotalProvisionalLine('x'),
        includesGSTEstimateDeliveryLine('x', 'x'),
        kmRoadRouteTripSLine('x', 'x'),
        cargoKgLine('x'),
        cargoMLine('x'),
        routeVerifiedSupplierLine('x'),
        retryLine('x'),
        supplierLine('x'),
        activeBackendVerifiedMembershipFeatureConnectLine('x'),
        orderedLine('x', 'x'),
        quantityShipLine('x'),
        acceptedShippedLine('x', 'x'),
        deliveriesPlannedLine('x'),
        warehouseLine('x'),
        trackingLine('x'),
        showDeliveryEventsLine('x'),
        signedClerkLine('x'),
        helpOrderLine('x'),
        codPayAmount('₹100'),
        codRecordedAmount('₹100'),
        codVerifiedAmount('₹100'),
        replaceQuantityDeal('2'),
        recoverCheckoutBody('₹100'),
        enterAtLeastChars(8),
        expiresLine('today'),
        shipmentConfirmTitle('today'),
        shipmentNumberLine('123'),
        stockQuantityLine('2', 'bag'),
        fromLine('Shop'),
        toLine('Site'),
        reasonLine('Damaged'),
        materialApprovedLine('123', '2'),
        deliveryWindowConfirmBody('today', 'tomorrow'),
        warehouseStateError(true),
        applicationStatusLabel('draft'),
        applicationStatusLabel('pending'),
        applicationStatusLabel('underReview'),
        applicationStatusLabel('changesRequested'),
        applicationStatusLabel('approved'),
        applicationStatusLabel('rejected'),
        applicationStatusLabel('suspended'),
        evidenceStatusLabel('verified'),
        evidenceStatusLabel('rejected'),
        evidenceStatusLabel('expired'),
        evidenceStatusLabel('uploaded'),
        evidenceStatusLabel('pending'),
        evidenceStatusLabel('reviewed'),
        evidenceStatusLabel(''),
        storeStatusLabel('OPEN'),
        storeStatusLabel('CLOSED'),
        storeStatusLabel(''),
        supplierStockStatusLabel('SUFFICIENT'),
        supplierStockStatusLabel('OUT_OF_STOCK'),
        supplierStockStatusLabel(''),
        shipmentStageLabel('pack'),
        shipmentStageLabel('dispatch'),
        shipmentStageLabel('out-for-delivery'),
        shipmentStageLabel(''),
        stockDirectionLabel('add'),
        stockDirectionLabel('damaged'),
        stockDirectionLabel('correctAdd'),
        stockDirectionLabel('correctRemove'),
        roleNameLabel('owner'),
        roleNameLabel('manager'),
        roleNameLabel('catalog'),
        roleNameLabel('inventory'),
        roleNameLabel('fulfillment'),
        roleNameLabel('finance'),
        roleNameLabel('viewer'),
        supportTopicLabel('Order issue'),
        supportTopicLabel('Refund request'),
        supportTopicLabel('Missing or damaged items'),
        supportTopicLabel('Delivery issue'),
        supportTopicLabel('Account help'),
        shipmentStatusLabel('planned'),
        shipmentStatusLabel('packed'),
        shipmentStatusLabel('dispatched'),
        shipmentStatusLabel('outForDelivery'),
        shipmentStatusLabel('partiallyDelivered'),
        shipmentStatusLabel('delivered'),
        shipmentStatusLabel('failed'),
        shipmentStatusLabel('returned'),
        shipmentStatusLabel('cancelled'),
        quoteStatusLabel('draft'),
        quoteStatusLabel('submitted'),
        quoteStatusLabel('revised'),
        quoteStatusLabel('accepted'),
        quoteStatusLabel('rejected'),
        quoteStatusLabel('withdrawn'),
        quoteStatusLabel('expired'),
        dashboardOrderStatusLabel('pendingAcceptance'),
        dashboardOrderStatusLabel('confirmed'),
        dashboardOrderStatusLabel('packing'),
        dashboardOrderStatusLabel('ready'),
        dashboardOrderStatusLabel('dispatched'),
        dashboardOrderStatusLabel('partiallyDelivered'),
        dashboardOrderStatusLabel('delivered'),
        dashboardOrderStatusLabel('cancelled'),
        dashboardOrderStatusLabel('rejected'),
        catalogListingStatusLabel('draft'),
        catalogListingStatusLabel('pending'),
        catalogListingStatusLabel('approved'),
        catalogListingStatusLabel('rejected'),
        catalogListingStatusLabel('suspended'),
        catalogListingStatusLabel('archived'),
        returnStatusLabel('requested'),
        returnStatusLabel('underReview'),
        returnStatusLabel('approved'),
        returnStatusLabel('rejected'),
        returnStatusLabel('inTransit'),
        returnStatusLabel('received'),
        returnStatusLabel('resolved'),
        returnStatusLabel('cancelled'),
        reviewStatusLabel('pending'),
        reviewStatusLabel('published'),
        reviewStatusLabel('hidden'),
        reviewStatusLabel('rejected'),
        evidenceTypeTitle('businessRegistration'),
        evidenceTypeTitle('gstCertificate'),
        suggestionStatusLabel('NEW'),
        suggestionStatusLabel('UNDER_REVIEW'),
        suggestionStatusLabel('SOURCED'),
        suggestionStatusLabel('DECLINED'),
        suggestionStatusLabel('DUPLICATE'),
        kStatusLabel('placed'),
        kStatusLabel('accepted'),
        kStatusLabel('preparing'),
        kStatusLabel('ready'),
        kStatusLabel('pickedUp'),
        kStatusLabel('atGate'),
        kStatusLabel('delivered'),
        kStatusLabel('cancelled'),
        paymentStatusLabel('NOT_STARTED', 'PLACED'),
        paymentStatusLabel('NOT_STARTED', 'CANCELLED'),
        paymentStatusLabel('NOT_CAPTURED', ''),
        paymentStatusLabel('PENDING', ''),
        paymentStatusLabel('CAPTURED_NEEDS_REVIEW', ''),
        paymentStatusLabel('CAPTURED', ''),
        paymentStatusLabel('COD_DUE', ''),
        paymentStatusLabel('COD_RECORDED_UNVERIFIED', ''),
        paymentStatusLabel('COD_VERIFIED', ''),
        paymentStatusLabel('', ''),
        paymentMethodLabel('COD'),
        paymentMethodLabel('UPI'),
        paymentMethodLabel('CARD'),
        paymentMethodLabel('NETBANKING'),
        paymentMethodLabel('WALLET'),
        paymentMethodLabel(''),
        specKeyLabel('brand'),
        specKeyLabel('size'),
        specKeyLabel('weight'),
        statusLabel('PENDING'),
        statusLabel('OUT_FOR_DELIVERY'),
        statusLabel('WAITING_CUSTOMER'),
      ];

  String get yourSite => _pick('your site', 'आपकी साइट', 'aapki site');
  String get couldNotVerifyApprovedOffers => _pick(
      'Could not verify approved offers.',
      'मंज़ूर रेट जांचे नहीं जा सके।',
      'Manzoor rate check nahi ho sake.');

  String get secureCustomerServicesNotConfigured => _pick(
      'Secure customer services are not configured for this build.',
      'इस बिल्ड के लिए सुरक्षित ग्राहक सेवा नहीं बनी है।',
      'Is build ke liye surakshit customer seva nahi bani hai.');
  String get replacementStatusUnavailable => _pick(
      'Replacement status unavailable. Refresh shipment tracking or contact Support.',
      'बदली स्थिति उपलब्ध नहीं। शिपमेंट जानकारी फिर देखें या मदद टीम से संपर्क करें।',
      'Badli sthiti uplabdh nahi. Shipment jaankari phir dekhein ya madad team se sampark karein.');
  String get replacementCancelledContactSupport => _pick(
      'Replacement cancelled. Contact Support with your case reference for next steps.',
      'बदली रद्द हो गई। अगले कदम के लिए केस नंबर के साथ मदद टीम से संपर्क करें।',
      'Badli cancel ho gayi. Agale kadam ke liye case number ke saath madad team se sampark karein.');
  String get replacementBeingPrepared => _pick(
      'Replacement is being prepared. Check shipment tracking for updates.',
      'बदली तैयार हो रही है। अपडेट के लिए शिपमेंट जानकारी देखें।',
      'Badli taiyaar ho rahi hai. Update ke liye shipment jaankari dekhein.');
  String get replacementOnItsWay => _pick(
      'Replacement is on its way. Track the linked shipment here.',
      'बदली रास्ते में है। जुड़ी शिपमेंट यहां देखें।',
      'Badli raaste mein hai. Judi shipment yahan dekhein.');
  String get replacementDeliveredCheckDetails => _pick(
      'Replacement delivered. Check the recorded delivery details.',
      'बदली पहुंच गई। दर्ज डिलीवरी जानकारी देखें।',
      'Badli pahunch gayi. Darj delivery jaankari dekhein.');
  String get replacementNeedsReview => _pick(
      'Replacement needs further review. Check the shipment and contact Support.',
      'बदली की और जांच चाहिए। शिपमेंट देखें और मदद टीम से संपर्क करें।',
      'Badli ki aur check chahiye. Shipment dekhein aur madad team se sampark karein.');
  String get photoTypeHint => _pick(
      'Use a JPEG, PNG, WebP, GIF, BMP, HEIC, or AVIF photo.',
      'JPEG, PNG, WebP, GIF, BMP, HEIC, या AVIF फोटो इस्तेमाल करें।',
      'JPEG, PNG, WebP, GIF, BMP, HEIC, ya AVIF photo istemal karein.');
  String get photoTooBig => _pick('Choose a photo of 8 MB or smaller.',
      '8 MB या छोटा फोटो चुनें।', '8 MB ya chhota photo chunein.');

  List<String> get allValues => [
        pleaseCheckAppConfiguration,
        constructionMaterials,
        announcement,
        registration,
        andWord,
        requiredQuantity,
        chooseHowSellMaterial,
        chooseOpeningTime,
        chooseClosingTime,
        chooseClosedDay,
        chooseDate,
        holidayClosures,
        maximumServiceableQuantity,
        dispatchMinimumMinutes,
        dispatchMaximumMinutes,
        transitMinimumMinutes,
        transitMaximumMinutes,
        cannotConfirmCoverage,
        cannotConfirmRate,
        vehicleClass,
        baseChargePerTrip,
        handlingPerTrip,
        chargePerVehicleKm,
        chargePerTonneKm,
        chargePerCubicMeterKm,
        vehicleCapacityKg,
        vehicleCapacityCubicMeter,
        financeInvoices,
        financeReturns,
        statements,
        invoicesAndCredit,
        verifiedDeliveredShipmentRequiredCod,
        codRecordedUnverified,
        warehouseNotSaved,
        stockEntryUnconfirmedRetry,
        stockEntryUnconfirmedClose,
        enterReason,
        yourBusiness,
        gstAndContact,
        billingAddress,
        reviewAndSubmit,
        enterShopBusinessName,
        tellBusinessRegisteredGst,
        enterBillingAddress,
        checkDetailsBeforeSending,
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
        rejectOrder,
        rejectThisOrderQuestion,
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
        savedOrdersSitesRemainSecurely,
        cancelThisOrderQuestion,
        onlyEligibleUnpaidOrdersCanBe,
        closeThisPaymentSessionQuestion,
        providerWillBeCheckedBeforeCancellation,
        replaceLostDeliveryCodeQuestion,
        previousCodeWillStopWorking,
        acceptThisQuotationQuestion,
        reviewMaterialUnitsFreightDelivery,
        cancelThisRequestQuestion,
        suppliersWillNoLongerBeAble,
        deleteThisAddressQuestion,
        existingOrdersRetainDeliveryDetails,
        archiveThisProjectQuestion,
        deactivateThisSiteQuestion,
        itsSitesPastOrdersPreserved,
        pastOrdersPreservedSiteCheckout,
        steelAndRebar,
        plumbingDepartment,
        paintAndFinishes,
        cementDepartment,
        readyMixConcreteDepartment,
        allMaterialsDepartment,
        replacementCancelledCaseReference,
        replacementPlannedOpenShipment,
        replacementPackedOpenShipment,
        replacementOnItsWayFollowStatus,
        replacementDeliveredCheckRecorded,
        replacementNeedsFurtherReview,
        replacementStatusUnavailableRefresh,
        splyzoBuildingNeedsJustNearby,
        clearFilter,
        moreMaterialsExistBeyondList,
        noMaterialsFoundTryAnotherCategory,
        publishedCategoriesAppearHere,
        allCategories,
        noMaterialsMatchSearch,
        weShowNearbySuppliersAfterChecking,
        tryAnotherMaterialSupplierNameDelivery,
        tryAnotherSizeRequestBulkQuotation,
        browseMaterialsGetStarted,
        materialsSubtotal,
        enterQuantityGreaterThanZero,
        notConfirmed,
        chooseActiveDeliveryCitySaveSite,
        chooseCity,
        enterArea,
        enterValid6DigitPinCode,
        noMaterialsAvailableRightNow,
        checkAgainLater,
        ordersPlacedCartAcceptedQuotationAppear,
        reviewPaymentAttempts,
        paymentHistoryAppearHereAfterPayment,
        shipmentDetailsAppearOnceSupplierCreates,
        supplierIssuedInvoicesCreditNotesAppear,
        taxableAmount,
        lineTotal,
        deliveryCharge2,
        eligibleDeliveredMaterialsSelectedOrderDet,
        whatWentWrong12Characters,
        deliveredSupplierOrder,
        contactSupportIfNeedHelpPayment,
        seeAll2,
        createMaterialRequestInviteSuppliers,
        savedDeliveryAddress,
        tryDifferentSearch,
        invitedSuppliersSubmitPricesDeliveryTerms,
        enterMaterialName,
        sizeSpecificationOptional,
        quantityNeededOptional,
        additionalNotesOptional,
        tFindMaterialCatalogSendUs,
        saveAddressCheckSupplierCoverageDelivery,
        deliveryCity,
        chooseActiveDeliveryCity,
        recipientName,
        buildingPlotStreet,
        areaLocality,
        digitNumber10,
        digitPinCode6,
        fieldRequired,
        enter6DigitPinCode,
        enterValid10DigitMobileNumber,
        tapHeartSupplierOfferFindHere,
        weReHereWheneverNeedHand,
        subject8Characters,
        tellUsHowWeHelp8,
        reply,
        publishedPolicyCouldNotFoundRefresh,
        keepMaterialsOrganisedBuildLocation,
        projectName,
        siteName,
        packSize,
        minimumOrder2,
        quantityStep,
        maximumOrder,
        notSet,
        gstRate2,
        gstIncludedPrice,
        visibleCustomers,
        usePositiveDecimal3Places,
        enterPriceSuchAs315315,
        productName,
        enterProductName,
        useShorterName,
        productCode,
        useLettersNumbersDotsDashesUnderscores,
        price,
        enterGstRate0100,
        unitsPack,
        minimumOrderQuantity,
        orderQuantityStep,
        maximumOrderQuantity,
        printedPriceMrp,
        enterRupeesSuchAs399399,
        codReceipts,
        cashReceipts,
        systemMovement,
        unknownListing,
        enterQuantityGreaterThanZero3,
        use3100LowercaseLettersNumbers,
        enterMobileNumber,
        enterValidMobileNumberSuchAs,
        gstinNotAllowedUnregisteredExemptBusinesse,
        enterValid15CharacterGstin,
        registrationWasSubmitted,
        splyzoVerifiesDocuments,
        approvedSupplierReceivesBusinessAccess,
        legalName2,
        progress,
        quantityExceedsOrder,
        weCouldNotConfirmDeliveryClose,
        checkQuantityAvailableStockThenTry,
        verificationFailedExpiredLockedUseValid,
        brandOptional,
        use3000Characters,
        newLabel,
        closed,
        mrp,
        onlyDeliveredSupplierOrdersReviewed,
        priceUnavailable,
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
        cannotReachSplyzoPreviousListingDataHas,
        cannotSubmitThisListingVerifyProductAnd,
        checkAndAcceptCurrentDeliveryWindows,
        checkExactRupeeAmountsAndSelectedArea,
        checkStockChange,
        checkExactQuantityWarehouseAndFormDetails,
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
        checkExactQuantityAndPriceValuesMinimums,
        cancellingReleasesAllocatedWarehouseStockBackTo1230,
        cartCouldReadPullRefreshPlace,
        letSGetConnected,
        chooseDeliverySite,
        categories2,
        categoriesAppearCatalogPublished,
        materialPartners,
        viewMoreMaterials,
        littleHelpBigBuild,
        questionsAboutOrderMaterial,
        photoPending,
        categoriesAvailableYet,
        categories3,
        materials2,
        group,
        seeMoreMaterials,
        tFindMaterial,
        tellWhatNeed,
        suggestProduct,
        deliveryPriceNeedsQuote,
        deliversArea,
        chooseDeliveryAddress,
        chooseAddress,
        searchSupplierName,
        clearSupplierSearch,
        changeAddress,
        matchingSuppliers,
        previousPage,
        moreSuppliers2,
        nothingHereYet,
        buildingMATERIAL,
        from,
        showingPreviouslyLoadedResults,
        materialDetails,
        viewCart,
        couldLoadSizesTryAgain,
        chooseSizeType,
        moreSizesTypes,
        description,
        specifications,
        returnExchangePolicy,
        aboutProduct,
        descriptionBeenPublishedYet,
        showLess,
        readMore,
        specificationsBeenPublishedYet,
        yes,
        no,
        chooseSupplierOfferViewReturnTerms,
        couldLoadOffersTryAgain,
        supplierOwnPricePackSizeOrder,
        moreSupplierOffersExistButCould,
        savedSupplierOfferUnavailableChooseAnother,
        moreMaterialDetailsMayAvailableNext,
        dismissCartMessage,
        material,
        chooseDeliveryAddressFirst,
        requestSupplierQuotationDelivery,
        quantityAvailableDirectDeliveryCheckStock,
        cartQuantityUpdated,
        addedCart,
        approvedSupplier,
        saveOffer,
        taxIncluded,
        taxCalculatedCheckout,
        selectedQuantityWasRestoredReviewSupplier,
        checkingStockDelivery,
        couldCheckAvailabilityTryAgain,
        deliveryConfirmedCheckout,
        chooseDeliveryAddressCheckAvailability,
        stockQuantity,
        enoughStock,
        stockVerified,
        openNow,
        storeClosed,
        openingHoursVerified,
        deliversSelectedAddress,
        deliverSelectedAddress,
        deliveryAreaVerified,
        askSupplierDeliveryQuotation,
        deliveryTimeMustConfirmedSupplier,
        checkAgain,
        decreaseQuantity2,
        increaseQuantity2,
        supplierDirectoryTemporarilyUnavailable,
        supplierStorefrontsAppearMaterialsBecomeAvailable,
        viewMaterials,
        checkingSimilarMaterials,
        couldLoadSimilarMaterialsTryAgain,
        similarProducts,
        pricesDeliveryCheckedAddressChooseOffer,
        moreSimilarMaterials,
        previousSimilarMaterials,
        moreSimilarMaterials2,
        cart2,
        chooseDeliveryAddressCheckout,
        checkPreviousOrder,
        cartEmpty,
        browseMaterials,
        dealSelectedFinalDiscountCheckedCheckout,
        chooseDeliveryAddress2,
        deliveryTaxesActiveDealDiscountsConfirmed,
        reviewCheckout,
        currentlyUnavailable,
        updateQuantity,
        saveQuantity,
        checkout,
        confirmDeliverySiteReviewOrder,
        addDeliveryAddress,
        addAddress,
        linkedConstructionSite,
        selectedSite,
        removeSiteLink,
        linkConstructionSiteOptional,
        changeLinkedSite,
        chooseConstructionSite,
        linkedSite,
        createSitesProfile,
        dailyDeals,
        selectedDealsApplyOriginalDeliveryAddress,
        selectedDealCouldVerifiedTurnDeals,
        applySelectedDailyDeals,
        finalPriceQuantityLimitsVerifiedCheckout,
        promotion,
        promotionCodeOptional,
        deliveryPriceNeedsConfirmation,
        supplierCannotProvideAutomaticDeliveryPrice,
        requestFreightQuote,
        addRequiredMaterialsSelectDeliverySite,
        orderSummary,
        priceQuoteCouldVerifiedCheckNew,
        supplierMustConfirmDeliveryWindowPlace,
        deliveryWindowWasWithdrawnExpiredCheck,
        supplierDelivery,
        deliveryWindowWithdrawnSupplier,
        deliveryWindowLongerValid,
        waitingSupplierConfirmation,
        checkDeliveryWindows,
        checkNewPrice,
        deliveryConfirmationLongerValid,
        checkLatestWindowsWindowWas,
        withdrawnExpiredCheckPrice,
        againConfirmNewDeliveryWindows,
        acceptedSupplierQuotation,
        acceptedQuotationFixesMaterialFreightAmounts,
        placeQuotedOrder,
        otherSizesTypesAvailableDealPrice,
        finalDiscountDeliveryConfirmedCheckout,
        dealEnded,
        chooseDealQuantity,
        page,
        nextProjectStartsHere,
        signManageCartOrdersDeliverySites,
        signSecurely,
        discount,
        tax,
        delivery,
        total,
        confirmDeliveryCityPINCode,
        locationFoundCheckDetailsContinuing,
        chooseDeliveryLocation,
        chooseCityAreaEnterPINCode,
        findingLocation,
        chooseSavedAddress,
        couldLoadCitiesRetry,
        deliveryCitiesAvailableYet,
        searchAreaEnterLocality,
        retryAreaSearch,
        showingFirstMatchingAreasTypeMore,
        checkDeliveryAvailabilityConfirmFullAddress,
        signSaveAddress,
        backLocationOptions,
        browseNow,
        chooseDeliveryLocationSeeAvailableMaterials,
        chooseLocation,
        sectionAvailableCurrentService,
        basedVerifiedDeliveredOrdersLastDays,
        couldLoadTryAgain,
        chooseDeliveryArea,
        verifiedDeliveryAreaAddress,
        deliveryAddressChangedOpenSectionAgain,
        moreMaterials,
        dealsRightNow,
        everyOrderEveryShipmentOnePlace,
        firstOrderAwaits,
        orderDetails,
        fullOrderReference,
        resumeExistingPayment,
        completeOrder,
        card,
        netBanking,
        cashDeliveryAvailableRightNow,
        paymentWindowClosedServerConfirmedPayment,
        materialsSuppliers,
        requestReturn,
        reviewSupplier,
        trackShipments,
        priceBreakdown,
        deliveryAddress2,
        reviewItemsReorder,
        checkingOrderRecords,
        couldCheckRecords,
        cancelUnpaidOrder,
        paymentAttempts,
        paymentWindowResponseConfirmationProviderVerified,
        paymentAttemptsYet,
        cancelPaymentSession,
        shipmentTracking,
        supplierManagesDeliveryShipmentBelowOwn,
        preparingDelivery,
        authorizedReplacementShipment,
        materialsRejectedDeliveryRecorded,
        replacementPartiallyRejected,
        awaitingExplicitSupportDispositionRefundReplacement,
        openShipmentSupportCase,
        getDeliveryConfirmationCode,
        minutesIssue,
        invoicesCreditNotes,
        invoicesIssuedYet,
        returnRequests,
        returnsRequested,
        returnApprovalRefundProcessingSeparateContact,
        selectMaterialsQuantitiesWantReviewedEligibility,
        reasonReturn,
        standardReturn,
        damagedIncorrectMaterials,
        attachPhotoPDF,
        photosPDFs,
        removeAttachment,
        submitReturnRequest,
        reviewSupplier2,
        helpOthersBuildBetter,
        readyReview,
        newReviewsAvailable,
        experienceOptionalCharacters,
        submitReview,
        refundStatus,
        refundsShownRecordedPaymentReconciliationWorkflow,
        refundsRecorded,
        bankCreditAwaitingConfirmation,
        pleaseAcceptTermsConditionsCreateAccount,
        sign,
        createAccount2,
        welcomeBack,
        signUpOrderBuildingMaterialsTrusted,
        loginContinueShoppingBuildingMaterials,
        fullName,
        mobileNumber2,
        email,
        mobileNumberEmail,
        password,
        confirmPassword,
        agree,
        termsConditions,
        privacyPolicy2,
        forgotPassword,
        signUp,
        login,
        orContinueWith,
        alreadyAccount,
        donTAccount,
        credentialsVerificationHandledSecureClerkSign,
        readFullAnnouncement,
        site,
        couldLoadCategories,
        nearbySuppliers,
        chooseDeliveryAddressSeeNearbySuppliers,
        couldLoadNearbySuppliers,
        suppliersDeliverAddressYet,
        dealDay,
        featuredProducts,
        bestSellingProducts,
        couldLoadMaterials,
        productsLivePricesAppearHere,
        tryAgain,
        viewPrice,
        view,
        returnTermsWereRecordedItemContact,
        returnTermsConfirmedContactSupportBuying,
        returnTermsPurchase,
        returnExchangeTerms,
        returnsAllowedSubjectConditionsBelow,
        standardReturnsAllowedUnderTheseTerms,
        exchangeAvailableSubjectConditions,
        standardExchangeOffered,
        conditions,
        exclusions,
        howGetHelp,
        contactSupportDamagedIncorrectMaterials,
        checkingReturnTerms,
        couldLoadReturnTermsTryAgain,
        bulkQuotations,
        bigPlansBetterSourcing,
        compareMaterialPricesFreightDeliveryTerms,
        requestQuotation,
        requests,
        chooseSellingUnit,
        tellWhatReBuilding,
        chooseMaterialsDeliverySiteInviteSuppliers,
        removeMaterial,
        addMaterial,
        deliverySite,
        addDeliveryAddressProfileFirst,
        inviteSuppliers,
        supplierChoicesAppearAddingMaterial,
        materialDeliveryNotesOptional,
        sendSuppliers,
        finishSendingRequest,
        requestRetainedSafeRetryConnectionInterruption,
        chooseMaterial,
        searchMaterials2,
        materialsFound,
        quotationRequest,
        requestedMaterials,
        supplierQuotations,
        waitingSupplierQuotations,
        provisionalQuotationSupplierMustLinkApproved,
        acceptQuotation,
        updateRequestedWaitSupplierSRevised,
        askSupplierUpdateQuote,
        requestStockedRevision2,
        continueCheckout2,
        cancelRequest,
        cannotFindMaterialNeedTellTeam,
        materialName,
        includePhoneNumbersAddressesPrivateContact,
        sendSuggestion,
        retrySameSuggestion,
        suggestionsYet,
        earlierSuggestions,
        latestSuggestions,
        productSuggestion,
        suggestionHistoryTruncated,
        productPhotosTruncated,
        reference,
        brand,
        size,
        notes,
        viewMaterial,
        updates,
        builtAround,
        account,
        welcomeSplyzo,
        materialsProjects,
        betterWayBuild,
        workspace,
        hereHelp,
        privacyPolicy3,
        splyzoMATERIALSWHATSNEXT,
        deliveryAddresses,
        deliverRightPlace,
        whereBuilding,
        selected,
        deliverHere,
        edit,
        deleteAddress,
        addDeliveryAddress2,
        newDeliveryAddress,
        editAddress,
        whereShouldDeliver,
        addSiteAddressContactDelivery,
        deliveryAvailableCityYetPleaseContact,
        landmarkOptional,
        addressLabel,
        eGNewHome,
        defaultDeliveryAddress,
        saveAddress,
        saveLittleInspiration,
        reviewLatestSupplierOffers,
        checkAvailability,
        removeSavedOffer,
        letSSortOut,
        sendMessageSupportTeamKeepEvery,
        createSupportRequest,
        conversations,
        supportRequests,
        newSupportRequest,
        sendRequest,
        supportConversation,
        loadingEarlierMessages,
        loadEarlierMessages,
        sendReply,
        policyUnavailable,
        projectsSites2,
        deliveryAddressUnavailableRelinkAddressCheckout,
        availableCheckout,
        addressNeedsAttention,
        projectActive,
        availableCheckout2,
        relinkAddress,
        editSite,
        deactivateSite,
        everySiteOrganised,
        groupConstructionSitesUnderProjectLink,
        createProject,
        nameProjectAddDeliverySiteSelect,
        projects,
        startFirstProject,
        addSite,
        editProject,
        archiveProject,
        independentSites,
        sitesWithoutProjectAppearHereShop,
        addConstructionSite,
        newProject,
        startName,
        manageProject,
        keepRelatedDeliveryLocationsTogetherPrevious,
        eGHomeRenovation,
        referenceOptional,
        projectStatus,
        saveProject,
        newConstructionSite,
        editConstructionSite,
        setUpDeliveryLocation,
        chooseSavedAddressOptionallyGroupSite,
        eGMainHouseBlock,
        chooseAvailableDeliveryAddress,
        manageDeliveryAddresses,
        projectOptional,
        project,
        linkedProjectActiveChooseActiveProject,
        vehicleAccessUnloadingNotesOptional,
        activeSite,
        allowSelectionCheckoutEligible,
        saveSite,
        whereDeliverChargesOpeningHours,
        returnedMaterialsCustomerFeedback,
        paymentsCashCollectionInvoices,
        supplierApplications,
        manageBusinessRegistrationDocuments,
        signOutAccount,
        returnsReviewsCouldVerifiedOldData,
        totalReceived,
        conditionMissingGoods,
        returnCurrentlyApprovedReceiptRefreshReview,
        supplierCareUnavailable,
        recheckSupplierAccess,
        returnsReviews2,
        returnsRefunds,
        splyzoApprovesReturnsReceivingGoodsAutomatically,
        returnClaims,
        customerReviews,
        chooseOrderSeeReturnRequests,
        supplierOrders,
        returnsBecomeVisibleAgainstCustomerOrder,
        supplierOrder,
        returnClaimsOrder,
        viewContainsServerVerifiedSupplierOwned,
        verified2,
        financeREFUNDED,
        confirmGoodsReceived,
        customerFeedback,
        splyzoSupportReviewsCustomerFeedback,
        customerReviewsYet,
        verifiedSupplierFeedbackAppearHere,
        searchOptions,
        optionsAvailableRefreshCatalog,
        matchesTryAnotherName,
        listingDetails,
        productPriceCustomersSee,
        editProduct,
        bulkDiscounts,
        offerLowerPriceCustomersBuyMore,
        bulkDiscountsYet,
        customersPayRegularPrice,
        visibleCustomersYet,
        productAwaitingIndependentCatalogApproval,
        manageProductPhotos,
        editBulkDiscounts,
        quantityPricing,
        setLowerPriceLargerOrders,
        minimumQuantity,
        unitPrice,
        addBulkDiscount,
        upDiscountsMustStartLargerQuantity,
        removeTiers,
        saveQuantityPricing,
        optional,
        selectProductCategory,
        howSellProduct,
        sessionNeedsVerificationCheckAccountTry,
        currentlyPermissionUploadProductPhotos,
        couldReachServerUploadPhotoCheck,
        photoCouldSavedTryAnotherPhoto,
        couldConfirmSaveRetrySameProduct,
        couldConfirmSaveCloseCheckProduct,
        couldSaveCheckValuesRetryReview,
        closeCheckProducts,
        discardChanges,
        lastSaveMaySucceededCheckProducts,
        unsavedProductDetailsSelectedPhotoLost,
        addProduct2,
        addClearPhotoProductDetailsPrice,
        productPhoto,
        photoCannotDisplayed,
        addProductPhotoOptional,
        changeProductPhoto,
        checkingPhotoSpace,
        photoSpaceCheckedSaving,
        checkPhotoSpace,
        removeSelectedPhoto,
        jpegPNGWebPOtherSupportedImages,
        productDetails,
        category,
        selectCategory,
        findExistingProduct,
        searchApprovedProducts,
        productDetails2,
        theseDetailsReviewedCatalogTeam,
        descriptionsSpecificationsAvailableServerYet,
        proposeNewProductInstead,
        howSell,
        selectUnitBagKgTonnePiece,
        priceSellingDetails,
        setSellingPriceTaxPackQuantity,
        gstRate,
        priceAlreadyIncludesGST,
        orderLimitsPrintedPrice,
        packSizeOrderLimitsLeaveThese,
        retrySameProduct,
        closeCheck,
        saveChanges,
        catalogUnavailable,
        retrySupplierCatalog,
        recheckSupplierPermissions,
        eGCementSteelSand,
        all,
        supplierListingsYet,
        matchingListings,
        addProductKeepWarehouse,
        matchProductsShownMoreProductsExist,
        tryAnotherProductName,
        listingsBecomePublicApproval,
        selectExactMaterialOption,
        matchingApprovedProducts,
        loadMoreProducts,
        photoSubmissions,
        approvedPhotosAppearSharedCatalogCannot,
        photoCapacityCheckedSubmitting,
        galleryFullWithdrawPendingPhotoAsk,
        uploadPhotoReview,
        refreshPhotoStatus,
        formatCannotDisplayedDevice,
        photoSubmissionsYet,
        loadMorePhotoSubmissions,
        uploadedSubmitted,
        awaitingApproval,
        privatePreview,
        submitProduct,
        supplierOverview,
        protectedBusinessFiguresRequireCurrentVerification,
        dashboardUnavailable,
        couldVerifyCurrentSupplierData,
        retryDashboard,
        newOrders2,
        activeOrders,
        warehouses,
        supplierOverview2,
        businessGlance,
        openMoreViewCustomerRequests,
        recentRecordsMeansThereMayMore,
        recentOrders,
        lastFiveOrders,
        ordersYet,
        newCustomerOrdersAppearHere,
        viewOrders,
        reviewOrders,
        revisionRejectedCheckDetailsPermissionsTry,
        submissionConfirmedRetrySameRevisionSafely,
        submissionConfirmedRefreshHistoryLeavingScreen,
        shopHours,
        deliveryETA,
        chooseShopSOpeningClosingTimes,
        addOpeningHours,
        closedDay,
        addClosureDate,
        clearClosureDates,
        approvedOffer,
        chooseApprovedMaterialOffer,
        searchApprovedOffers,
        activeDeliveryRate,
        couldVerifySavedRevisionsDeviceReopen,
        earlierRevisionAwaitingConfirmationRetrySame,
        serverSupportSafeRevisionSubmissionHistory,
        submitAvailabilityRevision,
        refreshReviewHistory,
        retrySameRevision,
        revisionsRecorded,
        awaitingReview,
        loadMoreRevisions,
        couldLoadRequestsTryAgain,
        confirmDeliveryWindowCustomerPlaceOrder,
        openDeliveryRequests,
        moreRequests,
        withdrawnCustomerNeedsNewQuote,
        chooseDeliveryWindow,
        withdrawConfirmation,
        settingsWereConfirmedRefreshTryingAgain,
        serviceableCitiesAvailableContactSplyzoAdmin,
        addDeliveryArea,
        chooseCityDeliveryAreaApprovedSplyzo,
        couldVerifyActiveAreas,
        activeSplyzoAreasCity,
        approvedArea,
        minimumOrderAmount2,
        eG,
        startDeliveringHere,
        minimum,
        enableArea,
        disableArea,
        enable,
        disable,
        flatDeliveryFee,
        freightRevalidatedCheckoutDistanceWeightPricing,
        baseFreight,
        handlingFee,
        freeDeliveryAboveOptional,
        saveFlatFreight,
        deliverySettingsUnavailable,
        deliveryCoverage,
        customersSeeFinalDeliveryChargeCheckout,
        storeHoursDeliveryTime,
        deliveryAreas2,
        seeChangeDeliveryFeesArea,
        deliveryAreasConfigured,
        chooseActiveAdminApprovedCityPIN,
        serving,
        paused,
        deliveryFeeSet,
        deliveryFeeNeedsSeparateQuote,
        truckDeliveryCharges,
        pauseArea,
        enableArea2,
        manageArea,
        savingMayCompletedCloseRefreshDelivery,
        tariffWasConfirmedCheckAccessVehicle,
        truckFreightTariff,
        replacesActiveTariffAreaCustomersReceive,
        saveFreightTariff,
        verifiedDeliveredShipment,
        cashReceiptNumber,
        noteOptional,
        receiptAcceptedConfirmCustomerCODSelection,
        submitCashRecord,
        financeAccessRestricted,
        approvedFinanceFulfillmentRolesMayView,
        financeUnavailable,
        recheckAccess,
        transferMarkedProcessedMayReachedBank,
        cashCollectedDeliveryNeedsFinanceApproval,
        settlementStatements,
        latestApprovedPaymentStatements,
        settlementStatements2,
        independentlyApprovedFinanceStatementsAppear,
        bankDepositConfirmedYet,
        commissionDueCashOrders,
        commissionDueCashOrdersReported,
        savedBankAccounts,
        verifiedBankAccountRecord,
        maskedAccountUnavailable,
        validatedBankVerification,
        approvedPayouts,
        bankTransferStatus,
        bankTransferRequestsRecorded,
        providerStatusBankStatement,
        orderPayments,
        actualSupplierOrdersVerifiedFinancialDocuments,
        eligibleOrderRecordsAvailable,
        selectOrder,
        retryOrderRecords,
        gstInvoices,
        couldCheckInvoicesTryAgain,
        issuedGSTDocumentYet,
        legalInvoiceDataBackendIssuedPDF,
        issueGSTInvoice,
        creditNotesReceivedReturns,
        fullReturnIndependentIssuerRequired,
        requestStatutoryGSTCreditNote,
        recordedCODCollections,
        codCashReceiptRecorded,
        claimRecordedCashYetVerified,
        recordCashCollectedDelivery,
        staffDeliveryPermissionsRecordCashCollection,
        warehouseCode,
        warehouseName,
        createInactive,
        activateWarehouse,
        deactivateWarehouse,
        activate,
        deactivate,
        movementsUnavailable,
        refreshSupplierPermissionsTryAgain,
        inventoryUnavailable,
        retryInventory,
        warehouseStock,
        stockHeldCustomerOrdersCannotMoved,
        updateStock,
        addWarehouse,
        moveStock,
        warehousesCurrentStatus,
        warehousesYet,
        createWarehouseActivatePostingStock,
        active,
        inactive,
        stockHistory,
        availableStock,
        seeTotalStockStockHeldOrders,
        stockPosted,
        approvedSuppliersRecordReceiptsActiveWarehouses,
        warehouseUnavailable,
        addStock,
        removeDamagedStock,
        correctStockIncrease,
        correctStockDecrease,
        chooseProduct,
        leaveStockEntry,
        checkStockHistoryMakingAnotherEntry,
        detailsEnteredBeenSaved,
        closeRefresh,
        productWarehouse,
        chooseWhereWantChangeStock,
        chooseProduct2,
        warehouse,
        warehouse2,
        warehouse3,
        availableStockCheckedSave,
        stockChange,
        whatWant,
        reasonChange,
        eGNewDeliveryWholesaler,
        reviewStockChange,
        retrySameEntry,
        verificationDocuments,
        uploadVerificationDocument,
        privatePDFJPEGPNGUpMB,
        documentType,
        chooseDocument,
        changeDocument,
        uploadDocument,
        accountAuthorizedReviewersAccessFileUploading,
        signAgainViewingPrivateApplications,
        supplierRegistration,
        growSplyzo,
        registerConstructionMaterialBusinessFollowIndependent,
        applications2,
        applications3,
        applicationYet,
        startVerifiedBusinessGSTInformationSplyzo,
        startSupplierApplication,
        applicationAwaitingReviewOpenTrackProgress,
        splyzoSUPPLIER,
        buildBusinessConfidence,
        verifiedClerkEmailRequired,
        applicationProgress,
        applicationReceived,
        businessEvidenceReview,
        independentApproval,
        verifyActiveSupplierAccess,
        refreshReviewStatus,
        documentChecklist2,
        actualReviewerDecisionsPrivateMediaObject,
        uploadPDFJPEGPNGDocumentUp,
        registeredLegalName,
        supplierDisplayName,
        nameCustomersSee,
        verifiedEmail,
        verifiedEmailRequired,
        gstRegistration,
        regularGST,
        compositionScheme,
        registeredGST,
        characterGSTIN,
        mobileNumber3,
        enterDigitIndianMobileNumber,
        billingAddressLine,
        digitPIN,
        registeredName,
        displayName,
        verifiedEmail2,
        mobileNumber4,
        billingCityPIN,
        submitApplication,
        reasonLeastCharacters,
        orderMaterialsRecordedTerms,
        termsOriginalOrderSnapshotsCurrentCatalog,
        dailyDealApplied,
        returnTermsRecordedVerifySupport,
        allowed,
        allowed2,
        ordersUnavailable,
        retryOrders,
        checkPaymentAvailableStockAcceptingOrder,
        ordersView,
        pullRefreshOrderList,
        viewOrderDetails,
        includesSpecialOffer,
        viewOrdersButCannotMakeChanges,
        shipments,
        loadMoreOrders,
        moreOrdersAvailableCountsAboveLower,
        freightTariff,
        rfqAccessRestricted,
        currentOWNERMANAGERCATALOGSupplierRole,
        invitationsUnavailable,
        retryInvitations,
        sendPriceEveryRequestedProductQuote,
        customerPriceRequests,
        chooseRequestSendPrice,
        openInvitations,
        customerRequestsPricesAppearHere,
        open,
        viewQuote,
        exactQuantitiesRequestedUnitsMustMatch,
        quoteHistoryUnavailable,
        cannotVerifyCurrentRevisionsQuoteSent,
        previousQuotes,
        customerAwardPaymentOrderFulfillment,
        quotationSubmittedYet,
        customerRequestedUpdateLinkEveryMaterial,
        prepareQuotation,
        reviseQuotation,
        rfqResponseDeadlinePassedNewQuotes,
        freightTariffsCouldLoadUseAgreed,
        supplierQuotation,
        everyMaterialRequiredFinalTotalsGST,
        linkMaterialApprovedExactOfferCustomer,
        approvedOfferLinkedProvisional,
        removeOfferLinkProvisional,
        unitPriceExcludingGST,
        exactAmountUpDecimals,
        gstEstimate,
        deliveryPricing,
        agreedDeliveryCharge,
        verifiedRoadDistanceKm,
        depotSiteUsingActualRoadRoute,
        distanceSource,
        exampleRouteCheckDateDepotSite,
        splyzoCalculatesFreightUsingCatalogLoad,
        deliveryCharge,
        deliveryTermsOptional,
        refreshQuoteHistoryFirst,
        submitQuotation,
        submittingAnotherRevisionReplacesPreviousSubmitted,
        splyzoSupplier,
        staging,
        switchSupplier,
        supplierWorkspace,
        seeWarehouseBalancesMovementsControlledStock,
        supplierWorkspace2,
        constructionMaterialsManagedConfidence,
        betterWayRunMaterialBusiness,
        listingsInventoryOrdersFulfillment,
        secureAccountAccessComingS02,
        supplierIdentityVerifiedSplyzo,
        accountConnectionRequired,
        supplierAccessVerified,
        s01DesignFoundationClerkSignLive,
        activeSupplierMembershipWasCheckedSplyzo,
        secureWorkspace,
        signApprovedSupplierAccountViewReal,
        planDelivery,
        chooseWarehouseEnterHowMuchProduct,
        sendWarehouse,
        enterAmountPlanSend,
        carrierNameOptional,
        trackingReferenceOptional,
        closeCheckDeliveries,
        createDelivery,
        customerIssuedDigitCode,
        receivedOptional,
        reasonQuantityRejected,
        damaged,
        wrongMaterial,
        shortDelivery,
        customerRefused,
        other,
        cancellationReasonMinCharacters,
        shipmentDataUnavailable,
        retryShipments,
        orderShipments,
        activateWarehouseStockAllocatingShipments,
        shipmentReviewRequired,
        newShipmentsHoldContactSupportCase,
        shipmentsPlanned,
        backendConfirmedWarehouseAllocationsAppearHere,
        unavailable,
        deliveryHistory,
        showFewerDeliveryEvents,
        confirmPacked,
        confirmDispatch,
        outDelivery,
        cancelShipment2,
        confirmDeliveryOTP,
        replacementCancelledContactSupportNextSteps,
        authorizedReplacementFollowCurrentShipmentStatus,
        deliveryConfirmed,
        deliveryExceptionRequiresIndependentAdminApproval,
        showingMostShipmentsOrder,
        secureSignCouldConnectCheckInternet,
        secureSignUnavailable,
        splyzoCouldVerifyAccessCheckConnection,
        clerkTestAuthenticationPreview,
        secureSplyzoAccount,
        testSignPhoneStagingBackendConfigured,
        signCreateAccountStoreDeliveryAccess,
        clerkDevelopmentInstanceBackendUnconfigured,
        rotateExposedClerkSecretTestingUse,
        signed,
        pleaseWait,
        continueClerk,
        createAccount3,
        signRecoverPassword,
        verifySplyzoAccess,
        applyPartnerApproval,
        signedOut,
        signedOutPhoneRemoteSignOut,
        avatarPlaceholder,
        productImage,
        confirmed,
        describeWhatNeedHelp,
        helpRequests,
        sendRequestSupportTeam,
        whatNeedHelp,
        describeProblem,
        requestsYet,
        loadOlderRequests,
        requestUpdates,
        supportTeam,
        you,
        loadOlderReplies,
        replySupport,
        yourSite,
        couldNotVerifyApprovedOffers,
        secureCustomerServicesNotConfigured,
        replacementStatusUnavailable,
        replacementCancelledContactSupport,
        replacementBeingPrepared,
        replacementOnItsWay,
        replacementDeliveredCheckDetails,
        replacementNeedsReview,
        photoTypeHint,
        photoTooBig,
        pickerMyProducts,
        pickerAllProducts,
        pickerHelp,
        pickerSearch,
        pickerSelling,
        pickerNotSelling,
        pickerStartSelling,
        pickerStopSelling,
        pickerStopQuestion,
        pickerStopHelp,
        pickerChangePrice,
        pickerSavePrice,
        pickerChooseUnit,
        pickerCheckPriceMin,
        pickerStockNote,
        pickerOpenStock,
        pickerDeliveryNote,
        pickerSaved,
        pickerStopped,
        pickerSaveFailed,
        pickerSomeNotSaved,
        pickerRetryAll,
        pickerLoadFailed,
        pickerNoProducts,
        pickerNoMasterProductsHelp,
        pickerNoMyProducts,
        pickerNoMyProductsHelp,
        pickerSeeAllProducts,
        pickerMissingButton,
        pickerMissingTitle,
        pickerMissingHelp,
        pickerMissingName,
        pickerMissingNote,
        pickerSendRequest,
        pickerRequestSent,
        pickerRequestFailed,
        pickerWriteName,
        pickerViewOnly,
        pickerBackToCategories,
        pickerPhotoComing,
        pickerPhotoComingHelp,
        pickerCategoriesFailed,
        pickerMoreProducts,
        pickerSearchTooLong,
        pickerVersionChanged,
        pickerSuspended,
        pickerNotApproved,
        pickerUnitNotAllowed,
        pickerProductGone,
        pickerNoUnit,
        pickerTurnedOn,
        pickerOnNotVisible,
        pickerNotVisibleHelp,
        pickerSavedOn,
        pickerSavedNotVisible,
        pickerGstEnterRate,
        pickerGstVerifiedFilled,
        pickerGstNotVerified,
        pickerAdminRejected,
        pickerAdminReviewPending,
        pickerMoreRowsExist,
        pickerMoreUnitsExist,
        pickerCheckTerms,
        pickerShopClosed,
        pickerCheckDelivery,
        pickerCheckStock,
        pickerTiersRetired,
        pickerListingNotApproved,
        pickerPolicyUnverified,
        pickerCodDisabled,
        pickerBlockerUnknown,
      ];

  String get documentChecklist => _pick(
        'Keep ready: shop registration paper, GST paper (if you have GST). Photo or PDF.',
        'तैयार रखें: दुकान रजिस्ट्रेशन कागज़, GST कागज़ (अगर GST है)। फोटो या PDF।',
        'Taiyaar rakhein: dukaan registration kagaz, GST kagaz (agar GST hai). Photo ya PDF.',
      );

  // Batch 9 supplier product picker: supplier only turns ready products
  // ON/OFF and sets price. No product creation, photo or category choice.
  String get pickerMyProducts =>
      _pick('My products', 'मेरे प्रोडक्ट', 'Mere product');
  String get pickerAllProducts =>
      _pick('All products', 'सभी प्रोडक्ट', 'Sabhi product');
  String get pickerHelp => _pick(
        'Turn ON what you sell. Set your price.',
        'जो बेचते हैं, उसे ON करें। अपना रेट डालें।',
        'Jo bechte hain, use ON karein. Apna rate daalein.',
      );
  String get pickerSearch => _pick(
        'Search product name',
        'प्रोडक्ट का नाम खोजें',
        'Product ka naam khojein',
      );
  String get pickerSelling => _pick('Selling', 'बेच रहे हैं', 'Bech rahe hain');
  String get pickerNotSelling =>
      _pick('Not selling', 'नहीं बेच रहे', 'Nahi bech rahe');
  String get pickerStartSelling =>
      _pick('Start selling', 'बेचना शुरू करें', 'Bechna shuru karein');
  String get pickerStopSelling =>
      _pick('Stop selling', 'बेचना बंद करें', 'Bechna band karein');
  String get pickerStopQuestion => _pick(
        'Stop selling this?',
        'क्या यह बेचना बंद करें?',
        'Kya yeh bechna band karein?',
      );
  String get pickerStopHelp => _pick(
        'Customers will not see this product from your shop.',
        'ग्राहकों को आपकी दुकान से यह प्रोडक्ट नहीं दिखेगा।',
        'Customer ko aapki dukaan se yeh product nahi dikhega.',
      );
  String get pickerChangePrice =>
      _pick('Change price', 'रेट बदलें', 'Rate badlein');
  String get pickerSavePrice => _pick('Save', 'सेव करें', 'Save karein');
  String get pickerChooseUnit =>
      _pick('Choose unit', 'इकाई चुनें', 'Ikai chunein');
  String get pickerCheckPriceMin => _pick(
        'Check price and minimum order. Both must be more than 0.',
        'रेट और कम से कम ऑर्डर जांचें। दोनों 0 से ज़्यादा हों।',
        'Rate aur kam se kam order check karein. Dono 0 se zyada hon.',
      );
  String get pickerStockNote => _pick(
        'Stock is managed in the Stock tab.',
        'स्टॉक, स्टॉक टैब में संभाला जाता है।',
        'Stock, Stock tab mein sambhala jata hai.',
      );
  String get pickerOpenStock =>
      _pick('Open stock', 'स्टॉक खोलें', 'Stock kholein');
  String get pickerDeliveryNote => _pick(
        'Delivery area and time are in Delivery areas.',
        'डिलीवरी इलाका और समय, डिलीवरी इलाकों में है।',
        'Delivery ilaaka aur samay, Delivery ilaakon mein hai.',
      );
  String get pickerSaved => _pick(
        'Saved. Customers can see it now.',
        'सेव हो गया। ग्राहक अब इसे देख सकते हैं।',
        'Save ho gaya. Customer ab ise dekh sakte hain.',
      );
  String get pickerStopped => _pick(
        'Stopped. Customers will not see it.',
        'बंद हो गया। ग्राहक इसे नहीं देखेंगे।',
        'Band ho gaya. Customer ise nahi dekhenge.',
      );
  String get pickerSaveFailed => _pick(
        'Not saved. Check internet, then try again.',
        'सेव नहीं हुआ। इंटरनेट जांचकर फिर कोशिश करें।',
        'Save nahi hua. Internet check karke phir try karein.',
      );
  String get pickerSomeNotSaved => _pick(
        'Some products are not saved. Tap Retry on them.',
        'कुछ प्रोडक्ट सेव नहीं हुए। उन पर फिर कोशिश दबाएं।',
        'Kuch product save nahi hue. Un par Retry dabayein.',
      );
  String get pickerRetryAll =>
      _pick('Retry all', 'सभी फिर कोशिश करें', 'Sabhi phir try karein');
  String get pickerLoadFailed => _pick(
        'Products did not load. Try again.',
        'प्रोडक्ट नहीं खुले। फिर कोशिश करें।',
        'Product nahi khule. Phir try karein.',
      );
  String get pickerNoProducts => _pick(
        'No products here yet.',
        'यहां अभी कोई प्रोडक्ट नहीं है।',
        'Yahan abhi koi product nahi hai.',
      );
  String get pickerNoMasterProductsHelp => _pick(
        'No master products are published yet. When admin publishes products, they will appear here for you to turn ON.',
        'अभी कोई मास्टर प्रोडक्ट प्रकाशित नहीं है। जब एडमिन प्रोडक्ट प्रकाशित करेगा, वे यहां ON करने के लिए दिखेंगे।',
        'Abhi koi master product publish nahi hai. Jab admin product publish karega, woh yahan ON karne ke liye dikhenge.',
      );
  String get pickerNoMyProducts => _pick(
        'You have not turned ON any product yet.',
        'आपने अभी कोई प्रोडक्ट ON नहीं किया है।',
        'Aapne abhi koi product ON nahi kiya hai.',
      );
  String get pickerNoMyProductsHelp => _pick(
        'Go to All products. Turn ON what you sell.',
        'सभी प्रोडक्ट में जाएं। जो बेचते हैं, उसे ON करें।',
        'Sabhi product mein jayein. Jo bechte hain, use ON karein.',
      );
  String get pickerSeeAllProducts =>
      _pick('See all products', 'सभी प्रोडक्ट देखें', 'Sabhi product dekhein');
  String get pickerMissingButton => _pick(
        'Product not found? Tell us',
        'प्रोडक्ट नहीं मिला? हमें बताएं',
        'Product nahi mila? Humein batayein',
      );
  String get pickerMissingTitle => _pick(
        'Tell us the missing product',
        'जो प्रोडक्ट नहीं है, वह बताएं',
        'Jo product nahi hai, woh batayein',
      );
  String get pickerMissingHelp => _pick(
        'Write the name. Our team will check and add it.',
        'नाम लिखें। हमारी टीम जांचकर जोड़ेगी।',
        'Naam likhein. Hamari team check karke jodegi.',
      );
  String get pickerMissingName =>
      _pick('Product name', 'प्रोडक्ट का नाम', 'Product ka naam');
  String get pickerMissingNote => _pick(
        'Brand or size (if you know)',
        'ब्रांड या साइज़ (अगर पता है)',
        'Brand ya size (agar pata hai)',
      );
  String get pickerSendRequest =>
      _pick('Send request', 'मांग भेजें', 'Maang bhejein');
  String get pickerRequestSent => _pick(
        'Request sent. Our team will check.',
        'मांग भेज दी। हमारी टीम जांचेगी।',
        'Maang bhej di. Hamari team check karegi.',
      );
  String get pickerRequestFailed => _pick(
        'Request not sent. Try again.',
        'मांग नहीं गई। फिर कोशिश करें।',
        'Maang nahi gayi. Phir try karein.',
      );
  String get pickerWriteName => _pick(
        'Write the product name.',
        'प्रोडक्ट का नाम लिखें।',
        'Product ka naam likhein.',
      );
  String get pickerViewOnly => _pick(
        'You can only see products. Owner or manager can change.',
        'आप सिर्फ़ प्रोडक्ट देख सकते हैं। मालिक या मैनेजर बदल सकता है।',
        'Aap sirf product dekh sakte hain. Malik ya manager badal sakta hai.',
      );
  String get pickerBackToCategories =>
      _pick('All types', 'सभी प्रकार', 'Sabhi type');
  String get pickerPhotoComing => _pick(
        'Photo coming soon',
        'फोटो जल्द आएगा',
        'Photo jald aayega',
      );
  String get pickerPhotoComingHelp => _pick(
        'Photo is not ready. You can sell this after the photo comes.',
        'फोटो तैयार नहीं है। फोटो आने के बाद आप इसे बेच सकते हैं।',
        'Photo taiyaar nahi hai. Photo aane ke baad aap ise bech sakte hain.',
      );
  String get pickerCategoriesFailed => _pick(
        'Product types did not load. Tap Retry, or see all products.',
        'प्रोडक्ट के प्रकार नहीं खुले। फिर कोशिश दबाएं, या सभी प्रोडक्ट देखें।',
        'Product ke type nahi khule. Retry dabayein, ya sabhi product dekhein.',
      );
  String get pickerMoreProducts => _pick(
        'More products are there. Search the name or choose a type.',
        'और प्रोडक्ट भी हैं। नाम खोजें या प्रकार चुनें।',
        'Aur product bhi hain. Naam khojein ya type chunein.',
      );
  String get pickerSearchTooLong => _pick(
        'Name is too long. Write a short name.',
        'नाम बहुत लंबा है। छोटा नाम लिखें।',
        'Naam bahut lamba hai. Chhota naam likhein.',
      );
  String get pickerVersionChanged => _pick(
        'This product changed. We refreshed it. Check and try again.',
        'यह प्रोडक्ट बदल गया। हमने फिर से देखा। जांचकर फिर कोशिश करें।',
        'Yeh product badal gaya. Humne phir se dekha. Check karke phir try karein.',
      );
  String get pickerSuspended => _pick(
        'Admin stopped this product. You cannot sell it now.',
        'एडमिन ने यह प्रोडक्ट रोका है। आप अभी इसे नहीं बेच सकते।',
        'Admin ne yeh product roka hai. Aap abhi ise nahi bech sakte.',
      );
  String get pickerNotApproved => _pick(
        'Your shop is not approved yet. After approval you can sell.',
        'आपकी दुकान अभी मंज़ूर नहीं है। मंज़ूरी के बाद आप बेच सकते हैं।',
        'Aapki dukaan abhi manzoor nahi hai. Manzoori ke baad aap bech sakte hain.',
      );
  String get pickerUnitNotAllowed => _pick(
        'This unit cannot be used here. Choose another unit.',
        'यह इकाई यहां नहीं चलेगी। दूसरी इकाई चुनें।',
        'Yeh ikai yahan nahi chalegi. Dusri ikai chunein.',
      );
  String get pickerProductGone => _pick(
        'This product is not available now. Refresh and see again.',
        'यह प्रोडक्ट अभी नहीं है। फिर देखें दबाकर दोबारा देखें।',
        'Yeh product abhi nahi hai. Phir dekhein dabakar dobara dekhein.',
      );
  String get pickerNoUnit => _pick(
        'Unit is not ready for this product. Try again later.',
        'इस प्रोडक्ट की इकाई तैयार नहीं है। बाद में फिर कोशिश करें।',
        'Is product ki ikai taiyaar nahi hai. Baad mein phir try karein.',
      );
  String get pickerTurnedOn => _pick(
        'Turned ON',
        'ON है',
        'ON hai',
      );
  String get pickerOnNotVisible => _pick(
        'ON, not visible yet',
        'ON है, अभी नहीं दिख रहा',
        'ON hai, abhi nahi dikh raha',
      );
  String get pickerNotVisibleHelp => _pick(
        'Customers cannot see it yet. Check stock, delivery area, delivery rate and shop time.',
        'ग्राहक अभी इसे नहीं देख सकते। स्टॉक, डिलीवरी इलाका, डिलीवरी रेट और दुकान का समय जांचें।',
        'Customer abhi ise nahi dekh sakte. Stock, delivery ilaaka, delivery rate aur dukaan ka time check karein.',
      );
  String get pickerSavedOn => _pick(
        'Saved and turned ON.',
        'सेव हो गया और ON है।',
        'Save ho gaya aur ON hai.',
      );
  String get pickerSavedNotVisible => _pick(
        'Saved and ON. Customers cannot see it yet. Check stock, delivery and shop time.',
        'सेव हो गया और ON है। ग्राहक अभी इसे नहीं देख सकते। स्टॉक, डिलीवरी और दुकान का समय जांचें।',
        'Save ho gaya aur ON hai. Customer abhi ise nahi dekh sakte. Stock, delivery aur dukaan ka time check karein.',
      );
  String get pickerGstEnterRate => _pick(
        'Write your GST rate. Write 0 if there is no GST.',
        'अपनी GST दर लिखें। GST न हो तो 0 लिखें।',
        'Apni GST dar likhein. GST na ho to 0 likhein.',
      );
  String get pickerGstVerifiedFilled => _pick(
        'Your GST is verified, so this rate is filled. Change it if needed.',
        'आपका GST जांचा हुआ है, इसलिए यह दर भरी है। ज़रूरत हो तो बदलें।',
        'Aapka GST check hua hai, isliye yeh dar bhari hai. Zaroorat ho to badlein.',
      );
  String get pickerGstNotVerified => _pick(
        'GST is not verified. Write 0, or get GST verified first.',
        'GST जांचा नहीं है। 0 लिखें, या पहले GST जांच कराएं।',
        'GST check nahi hai. 0 likhein, ya pehle GST check karayein.',
      );
  String get pickerAdminRejected => _pick(
        'Admin did not approve this. You cannot sell it now.',
        'एडमिन ने इसे मंज़ूर नहीं किया। आप अभी इसे नहीं बेच सकते।',
        'Admin ne ise manzoor nahi kiya. Aap abhi ise nahi bech sakte.',
      );
  String get pickerAdminReviewPending => _pick(
        'Admin is checking this. You can sell after approval.',
        'एडमिन इसे जांच रहा है। मंज़ूरी के बाद आप बेच सकते हैं।',
        'Admin ise check kar raha hai. Manzoori ke baad aap bech sakte hain.',
      );
  String get pickerMoreRowsExist => _pick(
        'More old rows for this product exist. Only the main rows are shown.',
        'इस प्रोडक्ट की और पुरानी लाइनें हैं। सिर्फ़ मुख्य लाइनें दिख रही हैं।',
        'Is product ki aur purani line hain. Sirf main line dikh rahi hain.',
      );
  String get pickerMoreUnitsExist => _pick(
        'More units exist for this product. Ask our team if your unit is missing.',
        'इस प्रोडक्ट की और इकाइयां हैं। आपकी इकाई न दिखे तो हमारी टीम से पूछें।',
        'Is product ki aur ikai hain. Aapki ikai na dikhe to hamari team se poochein.',
      );
  String get pickerCheckTerms => _pick(
        'Price or quantity for this product is wrong. Open it and set the price again.',
        'इस प्रोडक्ट का रेट या मात्रा गलत है। इसे खोलकर रेट फिर से डालें।',
        'Is product ka rate ya quantity galat hai. Ise kholkar rate phir se daalein.',
      );
  String get pickerShopClosed => _pick(
        'Shop is closed now. Customers can see it in shop time.',
        'दुकान अभी बंद है। दुकान के समय में ग्राहक इसे देख सकेंगे।',
        'Dukaan abhi band hai. Dukaan ke time mein customer ise dekh sakenge.',
      );
  String get pickerCheckDelivery => _pick(
        'Delivery area or delivery rate is not ready. Open Delivery areas and check.',
        'डिलीवरी इलाका या डिलीवरी रेट तैयार नहीं है। डिलीवरी इलाके खोलकर जांचें।',
        'Delivery ilaaka ya delivery rate taiyaar nahi hai. Delivery ilaake kholkar check karein.',
      );
  String get pickerCheckStock => _pick(
        'Stock is not ready. Open Stock and add stock.',
        'स्टॉक तैयार नहीं है। स्टॉक खोलकर स्टॉक डालें।',
        'Stock taiyaar nahi hai. Stock kholkar stock daalein.',
      );
  String get pickerListingNotApproved => _pick(
        'This product is not approved yet. You can sell after approval.',
        'यह प्रोडक्ट अभी मंज़ूर नहीं है। मंज़ूरी के बाद बेच सकते हैं।',
        'Yeh product abhi manzoor nahi hai. Manzoori ke baad bech sakte hain.',
      );
  String get pickerPolicyUnverified => _pick(
        'Shop policy is not verified yet. Complete policy checks first.',
        'दुकान की नीति अभी जांची नहीं है। पहले नीति जांच पूरी करें।',
        'Dukaan ki policy abhi check nahi hai. Pehle policy check poori karein.',
      );
  String get pickerCodDisabled => _pick(
        'Cash on delivery is off for your shop. Turn it on to sell.',
        'आपकी दुकान के लिए कैश ऑन डिलीवरी बंद है। बेचने के लिए चालू करें।',
        'Aapki dukaan ke liye cash on delivery band hai. Bechne ke liye chalu karein.',
      );
  String get pickerBlockerUnknown => _pick(
        'Customers cannot see it yet. Refresh, or ask our team.',
        'ग्राहक अभी इसे नहीं देख सकते। फिर देखें, या हमारी टीम से पूछें।',
        'Customer abhi ise nahi dekh sakte. Phir dekhein, ya hamari team se poochein.',
      );
  String get pickerTiersRetired => _pick(
        'Old quantity prices did not match the new price, so they were removed.',
        'पुराने मात्रा रेट नए रेट से नहीं मिले, इसलिए वे हटा दिए गए।',
        'Purane quantity rate naye rate se nahi mile, isliye woh hata diye gaye.',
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

  /// Non-dependent lookup for initState/async handlers, where
  /// dependOnInheritedWidgetOfExactType must not be called. In build
  /// methods prefer [of] so language changes rebuild the widget.
  static SplyzoStrings stringsOf(BuildContext context) {
    final scope = context.getInheritedWidgetOfExactType<SplyzoLanguageScope>();
    return SplyzoStrings(scope?.language ?? SplyzoLanguage.english);
  }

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
