# FM DX

„iPhone“ programėlė FM DX klausytojams: tropo prognozė žodžiais, be žemėlapių. Sukurta naudoti su „VoiceOver“.

## Ką ji daro

- Pasako, ką prognozė rodo tavo vietai ir kuria kryptimi sąlygos geriausios.
- Įvertina aštuonias kryptis: pagal MET Norway iki 400 km, pagal F5LEN ir Hepburn iki 1200 km.
- Įvertina kelią iki 47 Lietuvos vietų, kuriose yra FM siųstuvų, nesvarbu, kaip arti jos yra, ir iki kaimyninių šalių miestų.
- Rodo geriausius artimiausių dienų laikus ir kiekvieną prognozės žingsnį atskirai.
- Vietą ima iš telefono arba iš ranka įrašytų koordinačių.

## Skirtukai

- **Dabar**: dabartinė padėtis ir geriausi laikai pagal MET Norway, tolimesniems atstumams – F5LEN ir Hepburn.
- **Prognozė**: visi žingsniai, šaltinį galima pasirinkti.
- **Nustatymai**: tavo vieta, programėlės versija, duomenų paaiškinimai.

Lietuvos siųstuvai atsidaro iš eilutės „Lietuvos siųstuvai“. Pirmiausia eina tie, iki kurių yra pagerėjimas, paskui kiti pagal atstumą.

## Įdiegimas

Reikia „iOS 16“ arba naujesnės. Failas nepasirašytas, todėl diegiamas per „AltStore“. Pridėk šį šaltinį:

`https://github.com/vytska69/fm-dx-radar/releases/latest/download/altstore.json`

Arba pats parsisiųsk `FMDXRadar.ipa` iš [naujausios versijos](https://github.com/vytska69/fm-dx-radar/releases/latest).

## Ko prognozė neparodo

- Tai prognozė, ne stebėjimas. Jei ji sako, kad pagerėjimo nėra, stotis vis tiek gali praeiti geriau.
- Plonų oro sluoksnių prognozė gali neparodyti arba parodyti ne ten ir ne tada. MET Norway modelis smulkesnis, bet irgi klysta.
- Iki maždaug 150 km signalas svyruoja ir be tropo, pavyzdžiui, dėl atspindžių nuo lėktuvų.
- MET Norway duomenis programėlė ima maždaug kas 20 km, o F5LEN tinklelis yra maždaug 28 km, todėl labai artimų siųstuvų reikšmės dažnai sutampa.

## Duomenys

- [MET Norway](https://thredds.met.no/thredds/catalog/mepslatest/catalog.html), orų modelis MEPS: pagrindinė prognozė maždaug 450 km spinduliu ir 66 valandoms. Programėlė pati suranda stipriausiai bangas lenkiantį oro sluoksnį iki 2 km aukščio. Duomenų licencija CC BY 4.0.
- [F5LEN](https://tropo.f5len.org/WW/): pasaulinė lūžio rodiklio prognozė. Lygių ribos yra jo žemėlapio spalvų ribos, lygių pavadinimai mūsų.
- [Hepburn Tropo Index](https://www.dxinfocentre.com/tropo_eeu.html), William Hepburn: Rytų Europos žemėlapiai, indeksas nustatomas iš spalvų.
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
