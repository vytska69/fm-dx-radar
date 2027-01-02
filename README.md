# FM DX

„iPhone“ programėlė FM DX klausytojams: tropo prognozė žodžiais, be žemėlapių. Sukurta naudoti su „VoiceOver“.

## Ką ji daro

- Pasako, ką rodo prognozė tavo vietai ir kuria kryptimi sąlygos geriausios.
- Parodo pastarųjų dienų oro balionų matavimus iš Kauno ir kitos artimiausios stoties: ar ore buvo radijo bangas lenkiantis sluoksnis ir kokiame aukštyje.
- Įvertina aštuonias kryptis nuo 50 iki 1200 km.
- Įvertina kelią iki 47 Lietuvos vietų, kuriose yra FM siųstuvų, nesvarbu, kaip arti jos yra, ir iki kaimyninių šalių miestų.
- Rodo geriausius artimiausių dienų laikus ir kiekvieną prognozės žingsnį atskirai.
- Vietą ima iš telefono arba iš ranka įrašytų koordinačių.

## Skirtukai

- **Dabar**: balionų matavimai, dabartinė padėtis pagal F5LEN ir Hepburn, geriausi artimiausi laikai.
- **Prognozė**: visi žingsniai, šaltinį galima pasirinkti.
- **Nustatymai**: tavo vieta, programėlės versija, duomenų paaiškinimai.

Lietuvos siųstuvai atsidaro iš eilutės „Lietuvos siųstuvai“. Pirmiausia eina tie, iki kurių yra pagerėjimas, paskui kiti pagal atstumą.

## Įdiegimas

Reikia „iOS 16“ arba naujesnės. Failas nepasirašytas, todėl diegiamas per „AltStore“. Pridėk šį šaltinį:

`https://github.com/vytska69/fm-dx-radar/releases/latest/download/altstore.json`

Arba pats parsisiųsk `FMDXRadar.ipa` iš [naujausios versijos](https://github.com/vytska69/fm-dx-radar/releases/latest).

## Ko prognozė neparodo

- Tai prognozė, ne stebėjimas. Jei ji sako, kad pagerėjimo nėra, stotis vis tiek gali praeiti geriau.
- Plonų sluoksnių prognozė dažnai nemato. Juos gali parodyti balionas, bet jis Kaune kyla tik kartą per dieną, 12 val. pasaulio laiku.
- Iki maždaug 150 km signalas svyruoja ir be tropo, pavyzdžiui, dėl atspindžių nuo lėktuvų.
- F5LEN tinklelis yra maždaug 28 km, todėl labai artimų siųstuvų reikšmės dažnai sutampa.

## Duomenys

- [F5LEN](https://tropo.f5len.org/WW/): pasaulinė lūžio rodiklio prognozė. Lygių ribos yra jo žemėlapio spalvų ribos, lygių pavadinimai mūsų.
- [Hepburn Tropo Index](https://www.dxinfocentre.com/tropo_eeu.html), William Hepburn: Rytų Europos žemėlapiai, indeksas nustatomas iš spalvų.
- [Vajomingo universitetas](https://weather.uwyo.edu/upperair/sounding.shtml): meteorologinių balionų matavimai.
- [RRT FM leidimų sąrašas](http://epaslaugos.rrt.lt/bc/RadioA.aspx), 2026 m. gruodžio 30 d.: Lietuvos siųstuvų vietos.
- Bokštų koordinatės: [RRT televizijos stočių žemėlapis](https://arcgis.rrt.lt/portal/apps/webappviewer/index.html?id=2ba10280b6a04766ad7b9613198c65da) ir [Sigito Žilionio stočių sąrašas](https://www.zilionis.lt/rtv/).

Penkios vietos yra apytikslės, nes žinomas tik miestas ar kaimas, o ne bokštas: Anykščiai, Kybartai, Raseinių Liktėnai, Šilutės Šilmeižiai ir Visagino Karlos. Sąrašas yra faile `DXCore/Sources/DXCore/LithuanianSites.swift`.

## Kompiliavimas

Reikia „Xcode“ ir [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
swift test --package-path DXCore
xcodegen generate
open FMDXRadar.xcodeproj
```

`DXCore` yra skaičiavimai ir tekstai be sąsajos, jų testai veikia ir „Linux“ sistemoje. `App` yra pati programėlė. Kiekvienas pakeitimas `main` šakoje paleidžia testus, sukompiliuoja programėlę ir išleidžia naują versiją.
