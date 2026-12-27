# GYM

Дневник силовых тренировок для iPhone и Apple Watch.

- Тесты: `swift test`
- Установка на свой iPhone: `Tools/install_on_iphone.sh "<имя телефона>"`

## Выпуск

Каждый PR проверяется тестами и сборкой. Мерж в `main` ещё и подписывает сборку, загружает её в App Store Connect и отправляет
на проверку Apple. После одобрения версия выходит сама. Всё описано в `.github/workflows/app.yml` и `fastlane/Fastfile`.

Настроить один раз:

1. App Store Connect → Users and Access → Integrations → App Store Connect API: создать Team Key с ролью Admin и скачать `.p8`.
   Файл даётся скачать один раз.
2. В репозитории на GitHub, Settings → Secrets and variables → Actions, добавить секреты `ASC_KEY_ID`, `ASC_ISSUER_ID`,
   `ASC_PRIVATE_KEY` (всё содержимое `.p8`) и переменную `APP_STORE_UPLOAD` = `true`. Без переменной сборка только проверяется.
3. Первую версию отправить на проверку вручную: ей нужны снимки экрана, описание и анкета о данных. Следующие уходят сами.

- **Номер версии**: `1.0` из `MARKETING_VERSION` плюс номер запуска, например `1.0.42`.
- **«Что нового»** берётся из `fastlane/whats_new.txt`, его видят пользователи.
- **Если прошлая версия ещё на проверке**, новый мерж снимает её и отправляет свежую.
- **Остановить выпуск**: удалить переменную `APP_STORE_UPLOAD`.
