/// Hand-made profiles for well-known singers: region, style and era.
///
/// Format of each line: names (alternatives separated by "/") | regions | styles | eras | flags
///   regions: eg (Egyptian), gulf (Khaleeji), lev (Levantine), iq (Iraqi),
///            mag (Maghrebi), sd (Sudanese), ye (Yemeni), intl (international)
///   styles:  tarab, pop, shaabi, mahr (mahraganat), sheilat, rai, rap, dabke, nasheed
///   eras:    golden (before 1980), 80s, 90s, 00s, 10s, new (2020+)
///   flags:   calm, romantic, patriotic
/// Names are matched after Arabic normalisation, so hamza and taa marbuta
/// variants don't matter. Singers not listed here are classified automatically.
const String singerProfilesData = '''
أم كلثوم/ام كلثوم|eg|tarab|golden|romantic
محمد عبد الوهاب/عبد الوهاب|eg|tarab|golden|
عبد الحليم حافظ/عبد الحليم|eg|tarab|golden|romantic
فريد الأطرش/فريد الاطرش|eg|tarab|golden|romantic
شادية|eg|tarab,pop|golden|
نجاة الصغيرة/نجاة|eg|tarab|golden|romantic
فايزة أحمد|eg|tarab|golden|
ليلى مراد|eg|tarab|golden|
محمد فوزي|eg|tarab|golden|
محمد قنديل|eg|tarab|golden|
محمد رشدي|eg|shaabi|golden|
محمد العزبي|eg|shaabi|golden|
سيد درويش|eg|tarab|golden|patriotic
شريفة فاضل|eg|tarab|golden|
عفاف راضي|eg|tarab|golden,80s|
محرم فؤاد|eg|tarab|golden|
كارم محمود|eg|tarab|golden|
عبد المطلب/محمد عبد المطلب|eg|shaabi|golden|
هاني شاكر|eg|tarab,pop|80s,90s|romantic
محمد منير|eg|pop|80s,90s,00s|
علي الحجار|eg|tarab|80s,90s|
محمد الحلو|eg|tarab|80s,90s|
مدحت صالح|eg|tarab,pop|80s,90s|
محمد ثروت|eg|tarab|80s|
عمرو دياب|eg|pop|90s,00s,10s|romantic
محمد فؤاد|eg|pop|90s,00s|
مصطفى قمر|eg|pop|90s,00s|
إيهاب توفيق/ايهاب توفيق|eg|pop|90s,00s|
حميد الشاعري|eg|pop|80s,90s|
هشام عباس|eg|pop|90s|
علاء عبد الخالق|eg|pop|90s|
محمد محيي|eg|pop|90s|
أنغام/انغام|eg|pop,tarab|90s,00s,10s|romantic
تامر حسني|eg|pop|00s,10s,new|romantic
محمد حماقي/حماقي|eg|pop|00s,10s|romantic
شيرين عبد الوهاب/شيرين|eg|pop|00s,10s|romantic
آمال ماهر/امال ماهر|eg|tarab|00s,10s|
روبي|eg|pop|00s|
بهاء سلطان|eg|pop|00s,10s|
رامي صبري|eg|pop|10s,new|romantic
تامر عاشور|eg|pop|10s,new|romantic
أحمد سعد/احمد سعد|eg|pop,shaabi|10s,new|
محمد الشرنوبي|eg|pop|new|
عزيز الشافعي|eg|pop|10s|
حمزة نمرة|eg|pop|10s|
كايروكي|eg|pop|10s|
ريهام عبد الحكيم|eg|tarab|10s|
محمد عساف|lev|pop|10s|patriotic
ويجز|eg|rap|new|
مروان بابلو|eg|rap|new|
مروان موسى|eg|rap|new|
محمد رمضان|eg|mahr,rap|new|
عمر كمال|eg|shaabi,mahr|new|
حسن شاكوش|eg|mahr|new|
عصام صاصا|eg|mahr|new|
حمو بيكا|eg|mahr|new|
مسلم|eg|pop,mahr|new|
عنبة|eg|mahr|10s|
أوكا وأورتيجا/اوكا واورتيجا|eg|mahr|10s|
شعبان عبد الرحيم|eg|shaabi|00s|
أحمد عدوية/احمد عدوية|eg|shaabi|80s|
حكيم|eg|shaabi|90s,00s|
عبد الباسط حمودة|eg|shaabi|90s,00s|
محمود الليثي|eg|shaabi|10s|
رضا البحراوي|eg|shaabi|10s,new|
أحمد شيبة/احمد شيبة|eg|shaabi|10s|
سعد الصغير|eg|shaabi|00s|
بوسي|eg|shaabi|10s|
وردة الجزائرية/وردة|mag,eg|tarab|golden,80s|romantic
سميرة سعيد|mag,eg|pop|80s,90s,00s|
فيروز|lev|tarab|golden,80s|calm
وديع الصافي|lev|tarab|golden|
صباح|lev|tarab|golden|
نصري شمس الدين|lev|tarab|golden|
سميرة توفيق|lev|tarab,dabke|golden|
فهد بلان|lev|tarab|golden|
صباح فخري|lev|tarab|golden,80s|
زياد الرحباني|lev|pop|80s|calm
ماجدة الرومي|lev|tarab|80s,90s|calm
مارسيل خليفة|lev|tarab|80s|calm,patriotic
جوليا بطرس|lev|pop|90s,00s|patriotic
ميادة الحناوي|lev|tarab|80s|romantic
ملحم بركات|lev|tarab|80s,90s|
جورج وسوف|lev|tarab|80s,90s,00s|romantic
وليد توفيق|lev|pop|80s|
ذياب مشهور|lev|tarab|80s|
أصالة/اصالة/أصالة نصري|lev|tarab,pop|90s,00s,10s|romantic
وائل كفوري|lev|pop|90s,00s,10s|romantic
راغب علامة|lev|pop|90s,00s|
نجوى كرم|lev|pop,dabke|90s,00s,10s|
عاصي الحلاني|lev|dabke,pop|90s,00s|
ديانا حداد|lev,gulf|pop|90s,00s|
نانسي عجرم|lev|pop|00s,10s|
هيفاء وهبي|lev|pop|00s,10s|
إليسا/اليسا|lev|pop|00s,10s|romantic
ملحم زين|lev|pop,tarab|00s,10s|
فارس كرم|lev|dabke|00s,10s|
ميريام فارس|lev|pop|00s,10s|
كارول سماحة|lev|pop|00s|
رامي عياش|lev|pop|00s,10s|
مروان خوري|lev|pop|00s,10s|romantic
وائل جسار|lev|pop,tarab|00s,10s|romantic
معين شريف|lev|dabke,tarab|00s,10s|
علي الديك|lev|dabke|00s,10s|
حسين الديك|lev|dabke,pop|10s|
وفيق حبيب|lev|dabke|00s|
سارية السواس|lev|dabke,shaabi|00s,10s|
عمر سليمان|lev|dabke|00s,10s|
عمر العبداللات|lev|dabke,pop|00s,10s|patriotic
ديانا كرزون|lev|pop|00s|
يارا|lev|pop|00s,10s|
مايا دياب|lev|pop|10s|
ادم/آدم|lev|tarab,pop|10s|romantic
ناصيف زيتون|lev|pop|10s,new|romantic
عامر زيان|lev|pop|10s|
جوزيف عطية|lev|pop|10s|
الشامي|lev|pop,rap|new|
سيلاوي|lev|rap,pop|new|
محمد عبده|gulf|tarab|80s,90s,00s|romantic
طلال مداح|gulf|tarab|golden,80s|
عبد الكريم عبد القادر|gulf|tarab|golden,80s|
عبادي الجوهر|gulf|tarab|80s,90s|
عبد المجيد عبد الله|gulf|pop|90s,00s,10s|romantic
راشد الماجد|gulf|pop|90s,00s|
رابح صقر|gulf|pop|90s,00s,10s|
نبيل شعيل|gulf|pop|90s,00s|
عبد الله الرويشد|gulf|tarab|90s,00s|
نوال الكويتية/نوال|gulf|tarab,pop|90s,00s|romantic
خالد عبد الرحمن|gulf|tarab|90s|
ميحد حمد|gulf|tarab|90s|
أبو بكر سالم/ابو بكر سالم/أبوبكر سالم|ye,gulf|tarab|80s,90s|
حسين الجسمي|gulf|pop|00s,10s|patriotic
أحلام/احلام|gulf|pop|00s,10s|
ماجد المهندس|gulf,iq|pop|00s,10s|romantic
وليد الشامي|gulf|pop|00s,10s|
عيضة المنهالي|gulf|pop|00s,10s|
فؤاد عبد الواحد|gulf|pop|10s|
فهد الكبيسي|gulf|pop|10s|
مطرف المطرف|gulf|pop|10s|
شمة حمدان|gulf|pop|10s|
أصيل أبو بكر/اصيل ابو بكر|gulf,ye|pop|10s|
بلقيس|gulf,ye|pop|10s,new|
عايض|gulf|pop|10s,new|
داليا مبارك|gulf|pop|10s,new|
فهد بن فصلا|gulf|sheilat|10s|
محمد بن غرمان|gulf|sheilat|10s|
فلاح المسردي|gulf|sheilat|10s|
غريب آل مخلص/غريب ال مخلص|gulf|sheilat|10s|
صالح اليامي|gulf|sheilat|10s|
مشاري العفاسي|gulf|nasheed|00s,10s|
حمود الخضر|gulf|nasheed|10s|
ماهر زين|intl|nasheed|10s|
سامي يوسف|intl|nasheed|00s,10s|
كاظم الساهر|iq|tarab,pop|90s,00s,10s|romantic
ناظم الغزالي|iq|tarab|golden|
ياس خضر|iq|tarab|golden,80s|
سعدون جابر|iq|tarab|80s|
حسين نعمة|iq|tarab|80s|
حاتم العراقي|iq|pop|00s|
حسام الرسام|iq|pop|00s,10s|
رحمة رياض|iq|pop|10s|
محمد السالم|iq|pop|10s|
سيف نبيل|iq|pop|10s|
نور الزين|iq|pop|10s|
محمود التركي|iq|pop|10s,new|
الشاب خالد/خالد|mag|rai|90s,00s|
الشاب مامي/مامي|mag|rai|90s,00s|
الشاب حسني/حسني|mag|rai|90s|romantic
رشيد طه|mag|rai|90s|
الشاب بلال|mag|rai|00s,10s|
الشاب عقيل|mag|rai|00s|
بلال صغير|mag|rai|10s|
رضا الطلياني|mag|rai,pop|10s|
سولكينغ|mag|rap,rai|new|
سعد لمجرد|mag|pop|10s,new|
حاتم عمور|mag|pop|10s|
دنيا باطما|mag|pop|10s|
أسماء لمنور/اسماء لمنور|mag|pop|00s,10s|
عبد الوهاب الدكالي|mag|tarab|golden,80s|
نعيمة سميح|mag|tarab|80s|
لطفي بوشناق|mag|tarab|90s|patriotic
لطيفة|mag|pop|90s,00s|
صابر الرباعي|mag|tarab,pop|90s,00s|
ذكرى|mag|tarab|90s|romantic
محمد وردي|sd|tarab|golden,80s|patriotic
محمد الأمين/محمد الامين|sd|tarab|80s|
عثمان حسين|sd|tarab|golden|
سيد خليفة|sd|tarab|golden|
عبد الكريم الكابلي|sd|tarab|80s|
مصطفى سيد أحمد/مصطفى سيد احمد|sd|tarab|80s,90s|
أبو عركي البخيت/ابو عركي البخيت|sd|tarab|80s|
محمود عبد العزيز|sd|pop|90s,00s|
ندى القلعة|sd|shaabi|00s,10s|
طه سليمان|sd|pop|10s|
أيوب طارش/ايوب طارش|ye|tarab|80s|patriotic
فيصل علوي|ye|tarab|80s,90s|
حسين محب|ye|pop|00s,10s|
عمار العزكي|ye|pop|10s|
''';
