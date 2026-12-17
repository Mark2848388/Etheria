# ETHERIA: World of the Forgotten

Горизонтальная (landscape) top-down RPG на Flutter, без внешних пакетов.

## Игра
- Левая половина экрана: плавающий стик движения.
- «Удар»: меч Кая, зажми для серии ударов.
- «Магия»: заряд Лиры, сам летит в ближайшего врага (перезарядка 1.2 с).
- Собери 10 осколков Эфира: 6 лежат на карте, остальные выпадают из побеждённых теней.
- 5 сердец. Когда они кончатся, касание экрана начнёт игру заново.

## Как получить APK через GitHub Actions
1. Создай пустой репозиторий на GitHub и выложи туда содержимое этой папки:
   `git init && git add . && git commit -m "ETHERIA" && git branch -M main`
   `git remote add origin <URL репозитория> && git push -u origin main`
2. Открой вкладку **Actions**. Сборка «Build APK» запустится сама (или нажми **Run workflow**).
3. Через 5–8 минут открой завершённый запуск и скачай **etheria-apk** из блока Artifacts. Внутри `app-release.apk`.
4. Релиз с вечной ссылкой: `git tag v0.1.0 && git push origin v0.1.0`. APK появится в Releases.

Папку `android/` создаёт сам workflow (`flutter create`), в репозиторий её класть не нужно.
APK подписан debug-ключом: для установки на телефон этого достаточно, для Google Play нужен свой ключ.

## Локальный запуск
`flutter create . --platforms=android && flutter run`

## Структура
- `lib/main.dart` — вся игра (мир, бой, враги, управление, HUD).
- `assets/` — спрайт-листы PNG: kael, lyra (ряды юг/запад/восток/север по 4 кадра), run, enemy, tiles (32x32), obj.
- `.github/workflows/build-apk.yml` — сборка APK.
