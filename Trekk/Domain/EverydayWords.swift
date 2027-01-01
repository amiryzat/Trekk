import Foundation

/// Everyday things people write down in Malaysia and elsewhere, each in the category it belongs to. They stand beside the shops and
/// chains of `CategoryRules`. One line is "Category: words" or "Category/Subcategory: words", with the words as `normalizedName` leaves them.
/// The same text is in both apps, so change both. Food never gets a subcategory.
enum EverydayWords {
    static let rules: [(category: String, detail: String?, words: [String])] = text.split(separator: "\n").map { line in
        let colon = line.firstIndex(of: ":")!
        let place = line[..<colon].split(separator: "/", maxSplits: 1).map(String.init)
        return (place[0], place.count > 1 ? place[1] : nil, line[line.index(colon, offsetBy: 2)...].components(separatedBy: ", "))
    }

    private static let text = """
        Food: chicken, beef, lamb, mutton, pork, bacon, ham, sausage, hot dog, hotdog, frankfurter, salami, pepperoni, duck, fish, salmon, tuna, sardine
        Food: mackerel, anchovies, squid, calamari, octopus, cuttlefish, prawn, shrimp, crab, lobster, oyster, clam, mussel, scallop, cockle, eel, wagyu
        Food: offal, oxtail, liver, egg, eggs, omelette, omelet
        Food: milk, cheese, butter, yogurt, yoghurt, bread, toast, bun, buns, bagel, baguette, brioche, croissant, ciabatta, focaccia, flatbread, pita, naan
        Food: tortilla, sandwich, sandwiches, panini, rice, beras, oats, oatmeal, granola, muesli, cereal, porridge, congee, tofu, soup, broth, stew, chowder
        Food: gravy, ketchup, mayonnaise, chutney, hummus, honey, syrup, peanut butter, nutella
        Food: potato, potatoes, french fries, fries, chips, wedges, coleslaw, salad, nugget, drumstick, chicken wings, hot wings, meatball, meatloaf, ribs
        Food: ribeye, rib eye, sirloin, tenderloin, striploin, schnitzel, bratwurst, fish and chips, pie, pies, cottage pie, apple pie, quiche, casserole
        Food: barbecue, barbeque, roast
        Food: hamburger, cheeseburger, benjo, ramly, oblong, patty, daging, kambing, itik, telur, telor, udang, sotong, ketam, kerang, kepah, ikan, sardin
        Food: sosej, keju, mentega, susu, madu, kentang, goreng, bakar, lauk, lauk pauk, sarapan, makan malam, makan tengah hari, tapau, sahur, berbuka, iftar
        Food: bazar ramadan, bazaar ramadan, buffet, bufet, kenduri
        Food: kari, curry, kurma, korma, rendang, gulai, masak lemak, masak merah, masak hitam, asam pedas, assam pedas, singgang, sambal, sup, soto, lontong
        Food: ketupat, lemang, lemak cili api, pulut, lemper, bubur, sayur lodeh, ulam, acar, budu, tempoyak, serunding, pekasam, kicap, belacan, petai, tempe
        Food: tempeh, tauhu, taufu, yong tau foo, yong tofu, yong tau fu, fishball, fish ball, bebola, otak otak, lekor
        Food: mi goreng, mi rebus, mi kari, mi sup, mi bandung, mie, mihun, meehoon, bihun, beehoon, bee hoon, kuetiau, kuetiaw, kuey teow, kueh teow
        Food: kway teow, koay teow, kwetiau, char kway teow, chee cheong fun, cheong fun, wat tan hor, maggi, megi, indomie, mamee, vermicelli, instant noodle
        Food: roti, roti john, roti bakar, capati, chapati, chapathi, tosai, thosai, dosa, dosai, idli, vadai, uttapam, upma, idiyappam, puttu, putu mayam
        Food: putu piring, putu bambu, paratha, parotta, martabak, popiah, rojak, pasembur, cucur, jemput jemput, cekodok, cokodok, karipap, curry puff
        Food: kerepek, kerupuk, keripik, rempeyek, apam, apam balik, onde onde, ondeh ondeh, seri muka, dodol, bahulu, lapis legit, tapai, wajik, kaya, puding
        Food: jeli, agar agar
        Food: ais kacang, ais batu campur, ais, air kelapa, kelapa muda, air tebu, air mineral, mineral water, drinking water, air balang, air bandung, sirap
        Food: sirap bandung, teh, teh ais, teh tarik, teh o, teh o ais, teh c, teh panas, teh bunga, teh hijau, teh limau, limau ais, kopi, milo, nescafe
        Food: horlicks, neslo, barli, air buah, jus
        Food: drink, drinks, beverage, tea, lemonade, lemon tea, smoothie, milkshake, frappe, frappuccino, latte, cappuccino, americano, mocha, macchiato
        Food: flat white, long black, cold brew, matcha, chai latte, masala chai, lassi, coke, coca cola, pepsi, sprite, fanta, 100plus, 100 plus, 7up
        Food: red bull, monster energy, energy drink, soda, soft drink, mocktail, kombucha, ribena, yakult, vitagen, hot chocolate
        Food: meal, meals, lunch, dinner, breakfast, brunch, supper, takeaway, take away, takeout, snacking, western food, fast food, junk food, diner
        Food: pizzeria, trattoria, brasserie, rotisserie, cafeteria, kafeteria, coffeehouse, teahouse, tea house, tea room, food truck, food stall, gastropub
        Food: sashimi, tempura, udon, soba, donburi, gyudon, katsu, tonkatsu, onigiri, bento, takoyaki, okonomiyaki, yakitori, teriyaki, miso, mochi, taiyaki
        Food: yakisoba, omurice, oden, shabu shabu, sukiyaki, unagi, teppanyaki, tamago, karaage, gyoza, edamame, dorayaki, chawanmushi, izakaya, omakase
        Food: kimchi, bibimbap, bulgogi, tteokbokki, topokki, japchae, jajangmyeon, jjajangmyeon, samgyeopsal, kimbap, gimbap, ramyeon, ramyun, budae jjigae
        Food: jjigae, hotteok, bingsu, corn dog, corndog, samgyetang, naengmyeon, banchan
        Food: bak kut teh, char siu, char siew, siu yuk, siew yoke, siu mai, siew mai, shumai, siomay, har gow, xiao long bao, xiaolongbao, bao bun, pau
        Food: wonton, wantan, dumpling, jiaozi, mapo tofu, hot pot, hotpot, mala tang, malatang, mala xiang guo, chow mein, lo mein, ban mian, pan mee
        Food: yee sang, yusheng, lou sang, mooncake, tang yuan, tangyuan, nian gao, zongzi, bak chang, youtiao, yau char kwai, cakoi, lei cha, claypot
        Food: chop suey, kung pao, gong bao, sweet and sour, spring roll, egg roll, egg tart, tong sui, tau foo fah, taufufah, tau fu fah, bak kwa, bakkwa
        Food: lok lok, lo mai gai, chai tow kway, ngo hiang, lap cheong, peking duck
        Food: pad thai, pad kra pao, kra pao, kra pow, krapow, pad kaprao, pad see ew, tom yum, tomyum, som tam, khao soi, khao man gai, mango sticky rice
        Food: moo ping, mookata, mukata, larb, pho, banh mi, bun cha, bun bo hue, banh xeo, goi cuon, amok, loc lac
        Food: gado gado, ketoprak, karedok, rujak, pecel, pecel lele, gudeg, rawon, pempek, batagor, geprek, ayam geprek, gepuk, sop buntut, bakmi, bakpau
        Food: bakpia, bakwan, es teler, es campur, es teh, es buah, es cendol, klepon, cilok, seblak, betutu, opor, serabi, semur, tongseng, coto makassar
        Food: adobo, sinigang, lechon, lumpia, halo halo, sisig, pancit, kare kare, balut, longganisa, siopao, turon, ensaymada, bibingka, polvoron, pandesal
        Food: tandoori, masala, tikka, tikka masala, butter chicken, vindaloo, rogan josh, dal, dhal, dalcha, samosa, pakora, bhaji, pav bhaji, pani puri
        Food: panipuri, chaat, aloo, gulab jamun, jalebi, laddu, kheer, payasam, kulfi, halwa, barfi, murukku, muruku, papadom, papadam, papad, raita, paneer
        Food: pongal, rasam, sambar, nihari, haleem, karahi, khichdi, pulao, biriani, beriani, banana leaf, thali
        Food: shawarma, shawerma, syawarma, kebap, doner, falafel, tabbouleh, fattoush, kabsa, kebuli, maqluba, mansaf, kofta, kibbeh, baba ganoush, labneh
        Food: baklava, kunafa, knafeh, kunefe, basbousa, umm ali, turkish delight, gyros, souvlaki, moussaka, tzatziki, tagine, tajine, couscous, harira
        Food: shakshuka, lahmacun, borek, dolma, manti, pilaf, jollof, fufu, egusi, injera, suya, bunny chow, biltong, bobotie, peri peri, piri piri
        Food: pasta, spaghetti, spageti, spagetti, lasagna, lasagne, macaroni, makaroni, mac and cheese, mac n cheese, carbonara, bolognese, aglio olio
        Food: fettuccine, linguine, penne, fusilli, tagliatelle, ravioli, tortellini, gnocchi, risotto, arancini, bruschetta, calzone, antipasto, prosciutto
        Food: pepperoni pizza, mozzarella, parmesan, pesto, tiramisu, panna cotta, cannoli, affogato, biscotti
        Food: burrito, taco, tacos, quesadilla, nacho, enchilada, fajita, tamale, empanada, guacamole, churro, ceviche, arepa, feijoada, picanha, chimichurri
        Food: paella, tapas, chorizo, croquette, gazpacho, patatas bravas, pastel de nata, bacalhau, jambalaya, gumbo, grits, cornbread, clam chowder
        Food: buffalo wings, sloppy joe, pulled pork, poutine, philly cheesesteak, poke bowl, acai
        Food: fondue, raclette, ratatouille, bouillabaisse, boeuf bourguignon, coq au vin, foie gras, escargot, crepe, galette, souffle, goulash, pierogi
        Food: borscht, stroganoff, pelmeni, sauerkraut, pretzel, currywurst, stroopwafel, smorrebrod, haggis, bangers and mash, shepherd s pie
        Food: yorkshire pudding, full english, roast dinner, pasty, scone, crumpet
        Food: muffin, brownie, waffle, wafel, pancake, lempeng, cupcake, cheesecake, swiss roll, red velvet, trifle, pudding, custard, kastard, jelly, jello
        Food: mousse, parfait, sundae, sorbet, froyo, frozen yogurt, macaron, macaroon, eclair, profiterole, cream puff, puff pastry, tart, pavlova, meringue
        Food: caramel, karamel, toffee, fudge, nougat, truffle, praline, marzipan, gummy, gummies, lollipop, candies, sweets, gula gula, chewing gum
        Food: gula melaka, gula apong, popcorn, cracker, wafer, kerepek ubi, beef jerky, nuts, peanut, kacang, almond, cashew, pistachio, walnut, hazelnut
        Food: fruit, apples, epal, oranges, banana, pisang, pisang goreng, mango, mangga, watermelon, tembikai, pineapple, nanas, durian, rambutan, manggis
        Food: mangosteen, papaya, betik, jackfruit, nangka, cempedak, guava, jambu batu, dragon fruit, buah naga, strawberry, strawberries, blueberry
        Food: blueberries, grape, anggur, avocado, longan, lychee, laici, langsat, ciku, soursop, coconut, pomegranate, pomelo, passion fruit, cut fruit
        Food: buah potong, asam boi
        Food: garlic bread, garlic chicken, garlic prawn, onion rings, onion ring, vegetable soup, vegetable curry, vegetable rice, fried vegetable
        Food: mixed vegetable, tahu goreng, tahu sumedang, chicken rice, minum, water, ice, air kosong, air sejuk, air suam, corn, jagung, broccoli, brokoli
        Food: spinach, bayam, kangkung, mushroom, cendawan, cauliflower, cabbage, kobis, carrot, tomato, tomatoes, cucumber, timun, lettuce, asparagus
        Food: kimchi fried rice, fried rice, vegetarian, vegan, tapioca, ubi, keledek
        Food: ramly burger, pak gembus, xing fu tang, the alley, daboba, onezo, chatto, liho, wowtea, fire tiger, heytea, naixue, molly tea, happy lemon
        Food: kaw kaw, old chang kee, madam kwan s, papparich, pappa rich, us pizza, sangkaya, empire sushi, pepper lunch, seoul garden, johnny s restaurants
        Food: chili s, tgi fridays, tony roma s, nene chicken, bonchon, jollibee, mang inasal, chowking, mos burger, lotteria, matsuya, coco ichibanya
        Food: saizeriya, mom s touch, paris baguette, tous les jours, toast box, ya kun, breadtalk, swensen s, crystal jade, bengawan solo, wingstop
        Food: sweetgreen, dairy queen, cold stone, ben jerry s, haagen dazs, cinnabon, famous amos, panda express, chick fil a, raising cane s, in n out
        Food: arby s, carl s jr, hardee s, whataburger, little caesars, sbarro, panera, olive garden, applebee s, ihop, denny s, cheesecake factory
        Food: outback steakhouse, greggs, wagamama, itsu, peet s, dutch bros, blue bottle, gofood, foodora, glovo, talabat, zomato, swiggy
        Food: cadbury, kit kat, kitkat, snickers, hershey, toblerone, ferrero rocher, kinder bueno, oreo, pringles, twisties, mister potato, lay s, doritos
        Food: cornetto, gardenia, massimo, ayamas, dutch lady
        Groceries: susu tepung, milk powder, minyak zaitun, garam halus, vegetable, vegetables, sayuran, tepung, flour, sugar, gula, garam, bawang, onion
        Groceries: garlic, minyak masak, cooking oil, olive oil, barang dapur, barang basah, kitchen groceries, household groceries, tissue, tisu, toiletries
        Groceries: detergent, sabun basuh, sabun pencuci, dishwashing, ubat nyamuk, trash bag, garbage bag, plastik sampah
        Transport/Fuel: minyak, minyak motor, minyak kereta, isi minyak, petrol motor, petrol kereta
        Transport/Maintenance: minyak hitam, engine oil, tukar minyak, servis kereta, servis motor, service motor, service kereta, tayar, brek, puncture
        Transport/Maintenance: pancit tayar, repair kereta, repair motor, car repair, car battery
        Transport/Public Transport: tiket bas, bus ticket, tiket tren, train ticket, tiket keretapi, keretapi, train, tren, touch n go card
        Transport/Ride-hailing: e hailing, ehailing
        Transport/Parking: letak kereta, valet
        Transport: tambang
        Travel: flight, flight ticket, plane ticket, tiket flight, tiket kapal terbang, kapal terbang, passport, pasport, visa application, luggage, bagasi
        Travel: percutian, vacation, umrah, staycation
        Bills/Electricity: bil api, bil elektrik, bil letrik, electric bill
        Bills/Water: bil air
        Bills/Internet: bil internet, wifi, bil wifi
        Bills/Phone: bil telefon, phone bill, sim card, simkad, topup telefon, mobile data
        Shopping/Clothes & Accessories: clothes, clothing, tshirt, jeans, shorts, skirt, blouse, hoodie, sweater, cardigan, socks, stokin, stoking, selipar
        Shopping/Clothes & Accessories: slippers, sandal, sandals, sneakers, kain, jubah, kurta, baju kurung, baju raya, baju melayu, songkok, telekung, topi
        Shopping/Clothes & Accessories: belt, watch, jam tangan, beg, bag, bags, backpack, sunglasses, underwear, uniform, pyjamas, pajamas, wedding ring
        Shopping/Clothes & Accessories: cincin, necklace, rantai, bracelet, gelang, earrings
        Shopping/Electronics: apple watch, cable, kabel, usb, mouse, monitor, tablet, phone case, casing, screen protector, smartwatch, speaker, printer, ssd
        Shopping/Electronics: hard disk, hard drive, pendrive, thumbdrive, macbook, airpods, earpods, webcam, router, television, tv, coffee machine
        Shopping/Electronics: coffee maker, rice cooker, microwave, blender, air fryer, oven, fridge, peti sejuk, peti ais, washing machine, mesin basuh
        Shopping/Electronics: vacuum, raspberry pi
        Shopping: massimo dutti, mainan, toy, lego, banana republic
        Home/Furniture & Household: kitchen cabinet, kabinet dapur, mattress, tilam, bantal, pillow, langsir, curtain, curtains, sofa, katil, cadar, bedsheet
        Home/Furniture & Household: bed sheet, karpet, carpet, lampu, lamp, meja, kerusi, almari, cabinet, wardrobe, rak, shelf, coffee table, dining table
        Home/Furniture & Household: lunch box, lunchbox, food container, bekas makanan, water bottle, botol air, tumbler, kitchenware, periuk, kuali, pinggan
        Home/Furniture & Household: fish tank
        Home/Repairs & Tools: screwdriver, drill, hammer, paint, cat rumah, paip, mentol, light bulb, repair rumah, servis aircond, service aircond
        Home/Rent: rent, sewa bilik, bilik sewa, room rental, house rent
        Home: gas dapur, tong gas, cooking gas, gas tank
        Family/Pets: cat food, dog food, fish food, bird food, cat litter, pasir kucing, makanan kucing, makanan anjing, makanan haiwan, makanan ikan
        Family/Pets: makanan burung, kucing, whiskas, royal canin, friskies, pedigree
        Family/Children: baby food, baby milk, susu bayi, susu anak, susu formula, formula milk, diaper, diapers, pampers, lampin, stroller, pengasuh
        Family/Children: babysitter
        Health: medicine, medicines, ubat, ubat batuk, panadol, vitamin, vitamins, supplement, supplements, checkup, check up, medical checkup, blood test
        Health: x ray, xray, vaccine, vaksin, scaling, braces, contact lens, surgical mask, fish oil, minyak ikan, minyak urut, minyak angin, chicken pox
        Health: chickenpox, food poisoning, demam, first aid, plaster
        Personal Care: minyak wangi, minyak rambut, soap, sabun, sabun mandi, shower gel, body wash, toothpaste, ubat gigi, toothbrush, berus gigi, deodorant
        Personal Care: razor, pencukur, lotion, makeup, make up, mekap, gincu, lip balm, bedak, petroleum jelly, face wash, pencuci muka, face mask, syampu
        Personal Care: conditioner, hair dye, tuala wanita, sanitary pad, milk cleanser, body butter, shea butter, tea tree oil
        Entertainment/Movies, TV: movie, watch movie, movies, wayang, tiket wayang, tengok wayang, movie ticket
        Entertainment/Hobbies, games: game, games, video game, ps4, ps5, board game, gaming, hobby, hobi, fishing, memancing, pancing, umpan, camping, guitar
        Entertainment/Hobbies, games: gitar
        Entertainment/Culture, sport events: konsert, concert ticket, tiket konsert, tiket bola, muzium, zoo negara
        Entertainment/Active sport, fitness: football, futsal court, sewa futsal, bola sepak, racket, raket, shuttlecock, hiking, mendaki, tennis, swimming
        Entertainment/Active sport, fitness: swimming goggles
        Education/Stationery: pen, pencil, pensel, pensil, eraser, highlighter, kertas, notebook, buku nota, printing, print, photostat, fotostat
        Education: textbook, buku sekolah, buku rujukan, buku, exam, exam fee, peperiksaan, tuisyen, yuran sekolah, school fee, course, kursus, online course
        Education: kelas, seminar, workshop
        Gifts & Donations: birthday gift, birthday present, hadiah hari jadi, wedding gift, duit raya, angpow, angpau, ang pow, ang pau, bouquet, bunga
        Gifts & Donations: tabung masjid, tabung, derma masjid
        Finance: roadtax loan, bayar hutang, car loan, house loan, loan kereta, loan rumah, credit card fee, annual fee, late fee, tax, bank fee
        """
}
