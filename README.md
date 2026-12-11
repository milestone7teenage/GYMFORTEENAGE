<div align="center">

# Gym For Teenage

### Тренировки, прогресс и полезные привычки — в одном iOS-приложении

Простой трекер для подростков и начинающих. Планируй занятия, отмечай подходы и смотри историю прогресса — без рекламы и обязательной регистрации.

<p>
  <a href="https://github.com/milestone7teenage/GYMFORTEENAGE/actions/workflows/ios.yml"><img src="https://github.com/milestone7teenage/GYMFORTEENAGE/actions/workflows/ios.yml/badge.svg" alt="iOS CI"></a>
  <img src="https://img.shields.io/badge/iOS-17%2B-111827?logo=apple&logoColor=white" alt="iOS 17+">
  <img src="https://img.shields.io/badge/Swift-5.9%2B-F05138?logo=swift&logoColor=white" alt="Swift 5.9+">
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-16a34a.svg" alt="MIT License"></a>
</p>

[Возможности](#-возможности) · [Приватность](#-приватность) · [Запуск](#-запуск) · [CI и сборки](#-ci-и-сборки) · [Документация](#-документация)

**[Открыть сайт приложения →](https://milestone7teenage.github.io/GYMFORTEENAGE/)**

**[Скачать Gym For Teenage 1.7 →](https://github.com/milestone7teenage/GYMFORTEENAGE/releases/tag/1.7)**

</div>

---

## ✨ Возможности

<table>
  <tr>
    <td width="50%"><strong>🏋️ Тренировки</strong><br>Готовые планы, редактирование упражнений и техники, собственные тренировки, замена и перестановка упражнений.</td>
    <td width="50%"><strong>📝 Учёт подходов</strong><br>Сохраняй вес, повторы и состояние упражнений. Активная тренировка автоматически остаётся доступной после перезапуска.</td>
  </tr>
  <tr>
    <td><strong>📈 Прогресс</strong><br>История занятий, графики по упражнениям, частота тренировок и динамика измерений.</td>
    <td><strong>💧 Полезные привычки</strong><br>Учёт воды и напоминания, а также одноразовые и повторяющиеся задачи.</td>
  </tr>
  <tr>
    <td><strong>🤖 AI-помощник</strong><br>Чат и тренировочные инсайты через поддерживаемых AI-провайдеров — с отдельным управлением согласием и контекстом.</td>
    <td><strong>🔐 Резервные копии</strong><br>Экспорт и восстановление данных в JSON, чтобы перенести их или сохранить копию.</td>
  </tr>
</table>

## 🔒 Приватность

- История тренировок, измерения, вода и настройки сохраняются локально на устройстве.
- Для AI-функций приложение обращается к выбранному внешнему провайдеру. Передача контекста управляется настройками согласия.
- Ключи AI-провайдеров хранятся в системном Keychain.
- Резервная копия создаётся только по запросу пользователя.

## 🧰 Технологии

| | |
|---|---|
| Интерфейс | SwiftUI |
| Язык | Swift 5.9+ |
| Минимальная версия | iOS 17 |
| Хранение | Codable JSON, атомарное сохранение |
| Уведомления | UserNotifications |
| AI | Google Gemini и OpenRouter |

## 🚀 Запуск

Для сборки нужен Mac с Xcode 16 или новее.

```bash
git clone https://github.com/milestone7teenage/GYMFORTEENAGE.git
cd GYMFORTEENAGE
open GymForTeenage.xcodeproj
```

В Xcode выбери схему **GymForTeenage** и симулятор iPhone, затем нажми **Run**. Для AI-функций настрой провайдера и ключ в приложении; без этого основными возможностями трекера можно пользоваться локально.

## ✅ CI и сборки

GitHub Actions на macOS проверяет проект, собирает и запускает XCTest, выполняет статический анализ и готовит неподписанный IPA.

**[Открыть последние запуски CI →](https://github.com/milestone7teenage/GYMFORTEENAGE/actions)**

Неподписанный IPA — артефакт для дальнейшей подписи. Для установки на физическое устройство потребуется подходящая подпись приложения.

## 📲 Скачать приложение

Открой [релиз Gym For Teenage 1.7](https://github.com/milestone7teenage/GYMFORTEENAGE/releases/tag/1.7) и скачай `focus.ipa` в разделе **Assets**. Для установки на iPhone может потребоваться подпись IPA — проверь требования выбранного способа установки.

## 🗂 Структура проекта

```text
GymForTeenage/          SwiftUI-приложение и логика функций
GymForTeenageTests/     Unit- и интеграционные тесты
Assets/упражнения/      Иллюстрации упражнений
Assets.xcassets/        Каталог ресурсов и иконка приложения
scripts/                Проверка IPA и скрипты релиза
.github/workflows/      Сборка и проверки GitHub Actions
```

## 📚 Документация

| Документ | О чём |
|---|---|
| [CHANGELOG](CHANGELOG.md) | История изменений |
| [PRODUCT](PRODUCT.md) | Описание продукта |
| [ARCHITECTURE](ARCHITECTURE.md) | Устройство приложения |
| [AI_PRODUCT](AI_PRODUCT.md) | Возможности AI |
| [AI_ARCHITECTURE](AI_ARCHITECTURE.md) | Архитектура AI-функций |
| [ROADMAP](ROADMAP.md) | Планы развития |
| [CONTRIBUTING](CONTRIBUTING.md) | Как предложить изменения |
| [SECURITY](SECURITY.md) | Сообщение об уязвимостях |

## 🤝 Участие в проекте

Нашёл ошибку или хочешь предложить улучшение? Создай [Issue](https://github.com/milestone7teenage/GYMFORTEENAGE/issues) или Pull Request. Перед отправкой изменений проверь, что проект собирается и тесты проходят в Xcode.

## 📄 Лицензия

Проект распространяется по лицензии [MIT](LICENSE).

<div align="center">

**Сделано для тех, кто хочет тренироваться осознанно и видеть свой прогресс.**

</div>
