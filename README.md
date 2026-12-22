# bt_ladestation v2 (standalone)

Ladestationer til elbiler. Ingen afhængigheder (ingen ox_lib, ox_target, Renewed-Lib).

## Installation
1. Læg mappen i `resources` og tilføj `ensure bt_ladestation` EFTER dit framework og fuel-script.
2. Frameworket findes automatisk (ESX / QBCore / Qbox / vRP). Ellers brug `Config.Custom` i `config.lua`.
3. Fuel findes automatisk (ox_fuel/Renewed-Fuel, LegacyFuel/ps-fuel/cdn-fuel, ellers native).

## Brug
Hvis ladestikket sidder skævt: sæt Config.Debug = true og brug /btlad_dyse x y z rx ry rz live, og kopiér tallene ind i Config.Dyse.
Hvis stikket ikke rammer holderen på ladestanderen: /btlad_holder x y z og kopiér ind i Config.Holder.

Stil dig ved ladestanderen og tryk **E** (kan ændres i FiveM's tastindstillinger) → vælg Kontant/Kort →
gå til bilen og tryk **E** for at sætte stikket i → tryk **E** ved bilen for at afslutte.
Læg stikket tilbage ved at trykke **E** ved ladestanderen, når du har det i hånden.

## Telefon-app (lb-phone)
Appen "EnergiPlus" tilføjes automatisk når lb-phone kører. Den viser priser, kvitteringer og de nærmeste
ladestandere med GPS-knap. Læg dit eget ikon i `app/logo.png`.

## Performance
Ingen per-frame loops. Én hovedløkke der sover 1,5 sek. langt fra stationer. NUI bruger kun transform/opacity.

## Credits
Idé og 3D-modeller (`stream/`) stammer fra Renewed-Chargers af FjamZoo & uShifty (Renewed Scripts).