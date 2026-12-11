import Foundation

enum AIDataCategory: String, Codable, CaseIterable, Hashable {
    case chatMessages
    case exerciseHistory
    case waterIntake
    case bodyMeasurements
    case weeklyInsights
}

struct AIContextScope: Equatable {
    let category: AIDataCategory
    let exerciseID: String?
    let measurementKind: String?
    let startDate: Date
    let endDate: Date
}

struct AIContextSelection: Equatable {
    let scope: AIContextScope?
    let payloadJSON: String?
    let categories: Set<AIDataCategory>
    let clarification: String?

    var isPersonal: Bool { !categories.isEmpty }
}

private struct AIExerciseContext: Encodable {
    struct Entry: Encodable {
        struct Set: Encodable {
            let weight: String
            let repetitions: String
            let skipped: Bool
        }

        let date: String
        let workout: String
        let exercise: String
        let status: String
        let sets: [Set]
    }

    let category = "exercise_history"
    let period: String
    let entries: [Entry]
}

private struct AIWaterContext: Encodable {
    struct Entry: Encodable { let day: String; let milliliters: Int }
    let category = "water_intake"
    let period: String
    let entries: [Entry]
}

private struct AIMeasurementContext: Encodable {
    struct Entry: Encodable { let date: String; let value: Double; let unit: String }
    let category = "body_measurement"
    let period: String
    let kind: String
    let entries: [Entry]
}

private struct AIGeneralWorkoutContext: Encodable {
    struct Entry: Encodable {
        let date: String
        let workout: String
        let exercises: [ExerciseEntry]
        struct ExerciseEntry: Encodable {
            let name: String
            let sets: [Set]
            struct Set: Encodable {
                let weight: String
                let repetitions: String
                let skipped: Bool
            }
        }
    }
    let category = "workout_history"
    let period: String
    let entries: [Entry]
}

@MainActor
struct AIContextBuilder {
    private let calendar: Calendar
    private let timeZone: TimeZone

    init(calendar: Calendar = .current, timeZone: TimeZone = .current) {
        var configuredCalendar = calendar
        configuredCalendar.timeZone = timeZone
        self.calendar = configuredCalendar
        self.timeZone = timeZone
    }

    func build(
        for question: String,
        store: Store,
        activeScope: AIContextScope? = nil,
        now: Date = Date()
    ) -> AIContextSelection {
        let normalizedQuestion = Self.normalize(question)

        // Вычисляем period ДО проверки упражнений, так как он нужен для всех категорий
        let days = periodLength(in: normalizedQuestion, default: 30)
        let period = makePeriod(days: days, endingAt: now)

        // 1. Follow-up with activeScope has HIGHEST priority (before category detection)
        if isFollowUp(normalizedQuestion), let activeScope {
            // Direct water context collection without re-classification
            if activeScope.category == .waterIntake {
                let entries = store.water
                    .filter { dayDate($0.day).map { $0 >= period.start && $0 < period.end } ?? false }
                    .sorted { $0.day < $1.day }
                    .suffix(90)
                    .map { AIWaterContext.Entry(day: $0.day, milliliters: $0.ml) }
                return selection(scope: activeScope, payload: AIWaterContext(period: period.label, entries: entries), category: .waterIntake, clarification: nil)
            }
            // For other activeScopes, continue with normal build
            return build(scope: activeScope, question: normalizedQuestion, store: store, now: now)
        }

        // Используется для исключения вопросов о "рабочем весе" и "подходах" из bodyMeasurements
        let isWeightTrainingQuestion = normalizedQuestion.contains("рабочий вес") || normalizedQuestion.contains("подход") || normalizedQuestion.contains("тренировк")

        // 2. Water/hydration questions (contains water-related keywords by token boundaries)
        let questionTokens = normalizedQuestion.split(separator: " ")
        let waterKeywords = ["вода", "воды", "воду", "водой", "воде", "пью", "пил", "пила", "пить", "выпил", "мл", "литр", "литра", "литров", "гидратация", "гидратации"]
        // Короткие слова, которые допустимы только как точное совпадение токена («питание» не должно считаться водой)
        let exactWaterKeywords: Set<String> = ["пит"]
        let hasWaterKeyword = questionTokens.contains { token in
            let tokenStr = String(token)
            if exactWaterKeywords.contains(tokenStr) { return true }
            return waterKeywords.contains { kw in tokenStr == kw || tokenStr.hasPrefix(kw) || tokenStr.hasSuffix(kw) }
        }
        if hasWaterKeyword {
            let scope = AIContextScope(category: .waterIntake, exerciseID: nil, measurementKind: nil, startDate: period.start, endDate: period.end)
            let entries = store.water
                .filter { dayDate($0.day).map { $0 >= period.start && $0 < period.end } ?? false }
                .sorted { $0.day < $1.day }
                .suffix(90)
                .map { AIWaterContext.Entry(day: $0.day, milliliters: $0.ml) }
            return selection(scope: scope, payload: AIWaterContext(period: period.label, entries: entries), category: .waterIntake, clarification: nil)
        }

        // 3. Body measurement specific questions (ПЕРЕД упражнениями, но исключаем вопросы о тренировках)
        if !isWeightTrainingQuestion && (normalizedQuestion.contains("рост") || normalizedQuestion.contains("масса тела") || normalizedQuestion.contains("вес тела") || normalizedQuestion.contains("похудел") || normalizedQuestion.contains("набрал вес")) {
            let kind = normalizedQuestion.contains("рост") ? "height" : "weight"
            let scope = AIContextScope(category: .bodyMeasurements, exerciseID: nil, measurementKind: kind, startDate: period.start, endDate: period.end)
            let entries = store.measures
                .filter { $0.kind == kind && $0.date >= period.start && $0.date < period.end }
                .sorted { $0.date < $1.date }
                .suffix(50)
                .map { AIMeasurementContext.Entry(date: dayString($0.date), value: $0.value, unit: kind == "weight" ? "kg" : "cm") }
            return selection(scope: scope, payload: AIMeasurementContext(period: period.label, kind: kind, entries: entries), category: .bodyMeasurements, clarification: nil)
        }

        // ТОЛЬКО ПОСЛЕ проверок на воду и измерения тела проверяем упражнения
        let matches = matchingExercises(in: normalizedQuestion)
        if matches.count > 1 {
            let names = matches.prefix(6).map(\.title).joined(separator: ", ")
            return AIContextSelection(
                scope: nil,
                payloadJSON: nil,
                categories: [],
                clarification: "Уточни, пожалуйста, какое именно упражнение ты имеешь в виду: \(names)."
            )
        }

        if let exercise = matches.first {
            let scope = AIContextScope(category: .exerciseHistory, exerciseID: exercise.id, measurementKind: nil, startDate: period.start, endDate: period.end)
            let entries = buildExerciseHistory(for: exercise, store: store, period: period)
            let payload = AIExerciseContext(period: period.label, entries: entries)
            return selection(scope: scope, payload: payload, category: .exerciseHistory, clarification: nil)
        }

        // 4. Generic body measurement (just "вес" or "измерен") - также с исключением для тренировочных вопросов
        if !isWeightTrainingQuestion && (normalizedQuestion.contains("вес") || normalizedQuestion.contains("измерен")) {
            let kind = normalizedQuestion.contains("рост") ? "height" : "weight"
            let scope = AIContextScope(category: .bodyMeasurements, exerciseID: nil, measurementKind: kind, startDate: period.start, endDate: period.end)
            let entries = store.measures
                .filter { $0.kind == kind && $0.date >= period.start && $0.date < period.end }
                .sorted { $0.date < $1.date }
                .suffix(50)
                .map { AIMeasurementContext.Entry(date: dayString($0.date), value: $0.value, unit: kind == "weight" ? "kg" : "cm") }
            return selection(scope: scope, payload: AIMeasurementContext(period: period.label, kind: kind, entries: entries), category: .bodyMeasurements, clarification: nil)
        }

        // 5. General workout question (explicit workout/weight/program keywords, but NOT water/body)
        if isGeneralWorkoutQuestion(normalizedQuestion) {
            let scope = AIContextScope(category: .exerciseHistory, exerciseID: nil, measurementKind: nil, startDate: period.start, endDate: period.end)
            let entries = buildGeneralWorkoutHistory(store: store, period: period)
            let payload = AIGeneralWorkoutContext(period: period.label, entries: entries)
            return selection(scope: scope, payload: payload, category: .exerciseHistory, clarification: nil)
        }

        // 6. Weekly insights
        if normalizedQuestion.contains("недел") || normalizedQuestion.contains("сводк") || normalizedQuestion.contains("обзор") || normalizedQuestion.contains("мой прогресс") || normalizedQuestion.contains("мои трениров") {
            let scope = AIContextScope(category: .weeklyInsights, exerciseID: nil, measurementKind: nil, startDate: period.start, endDate: period.end)
            return AIContextSelection(scope: scope, payloadJSON: nil, categories: [.weeklyInsights], clarification: nil)
        }

        return AIContextSelection(scope: nil, payloadJSON: nil, categories: [], clarification: nil)
    }

    private func buildExerciseHistory(for exercise: Exercise, store: Store, period: (start: Date, end: Date, label: String)) -> [AIExerciseContext.Entry] {
        var entries: [AIExerciseContext.Entry] = []

        // Активная тренировка учитывается всегда (даже если за сегодня уже есть запись) и первой, т.к. самая свежая.
        if let session = store.session,
           let log = session.exercises.first(where: { logMatches($0, exerciseID: exercise.id) }),
           log.status != "skipped" {
            let sets = loggedSets(log, includeUnfilled: true)
            if !sets.isEmpty {
                entries.append(AIExerciseContext.Entry(
                    date: dayString(session.started),
                    workout: activeWorkoutTitle(workoutID: session.workoutID),
                    exercise: exercise.title,
                    status: log.status,
                    sets: sets.map { .init(weight: $0.weight, repetitions: $0.reps, skipped: $0.skipped) }
                ))
            }
        }

        let historyRecords = store.records
            .filter { $0.date >= period.start && $0.date < period.end }
            .sorted { $0.date > $1.date }

        for record in historyRecords where entries.count < 8 {
            guard let log = record.exercises.first(where: { logMatches($0, exerciseID: exercise.id) }),
                  log.status != "skipped" else { continue }
            let sets = loggedSets(log, includeUnfilled: false)
            guard !sets.isEmpty else { continue }
            entries.append(AIExerciseContext.Entry(
                date: dayString(record.date),
                workout: workoutTitle(name: record.name, workoutID: record.workoutID),
                exercise: exercise.title,
                status: log.status,
                sets: sets.map { .init(weight: $0.weight, repetitions: $0.reps, skipped: $0.skipped) }
            ))
        }

        return Array(entries.prefix(8))
    }

    private func buildGeneralWorkoutHistory(store: Store, period: (start: Date, end: Date, label: String)) -> [AIGeneralWorkoutContext.Entry] {
        var entries: [AIGeneralWorkoutContext.Entry] = []

        // Активная тренировка всегда добавляется первой, независимо от записей за сегодня.
        if let session = store.session {
            let exerciseEntries = generalExerciseEntries(session.exercises, includeUnfilled: true)
            if !exerciseEntries.isEmpty {
                entries.append(AIGeneralWorkoutContext.Entry(
                    date: dayString(session.started),
                    workout: activeWorkoutTitle(workoutID: session.workoutID),
                    exercises: exerciseEntries
                ))
            }
        }

        let recentRecords = store.records
            .filter { $0.date >= period.start && $0.date < period.end }
            .sorted { $0.date > $1.date }
            .prefix(5)

        for record in recentRecords {
            let exerciseEntries = generalExerciseEntries(record.exercises, includeUnfilled: false)
            if !exerciseEntries.isEmpty {
                entries.append(AIGeneralWorkoutContext.Entry(
                    date: dayString(record.date),
                    workout: workoutTitle(name: record.name, workoutID: record.workoutID),
                    exercises: exerciseEntries
                ))
            }
        }

        return entries
    }

    private func generalExerciseEntries(_ logs: [ExerciseLog], includeUnfilled: Bool) -> [AIGeneralWorkoutContext.Entry.ExerciseEntry] {
        logs.compactMap { log -> AIGeneralWorkoutContext.Entry.ExerciseEntry? in
            guard log.status != "skipped", let exercise = performedExercise(log) else { return nil }
            let sets = loggedSets(log, includeUnfilled: includeUnfilled)
            guard !sets.isEmpty else { return nil }
            return AIGeneralWorkoutContext.Entry.ExerciseEntry(
                name: exercise.title,
                sets: sets.map { .init(weight: $0.weight, repetitions: $0.reps, skipped: $0.skipped) }
            )
        }
    }

    /// Подходы лога. Для активной тренировки незаполненные подходы сохраняются (вес/повторы ещё не введены).
    private func loggedSets(_ log: ExerciseLog, includeUnfilled: Bool) -> [SetLog] {
        log.sets.filter { set in
            guard !set.skipped else { return false }
            return includeUnfilled || (!set.weight.isEmpty && !set.reps.isEmpty)
        }
    }

    private func logMatches(_ log: ExerciseLog, exerciseID: String) -> Bool {
        log.exerciseID == exerciseID || log.actualID == exerciseID
    }

    /// Фактически выполненное упражнение (с учётом замены), иначе исходное из шаблона.
    private func performedExercise(_ log: ExerciseLog) -> Exercise? {
        Catalog.all.first { $0.id == log.actualID } ?? Catalog.all.first { $0.id == log.exerciseID }
    }

    private func workoutTitle(name: String, workoutID: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return Catalog.workouts.first { $0.id == workoutID }?.title ?? "Тренировка"
    }

    private func activeWorkoutTitle(workoutID: String) -> String {
        let day = ["w1": "вт", "w2": "чт", "w3": "сб"][workoutID]
        return "Активная тренировка (\(day ?? workoutTitle(name: "", workoutID: workoutID)))"
    }

    private func isGeneralWorkoutQuestion(_ question: String) -> Bool {
        let workoutKeywords = ["трен", "упражнен", "подход", "рабочий вес", "программ", "план", "сегодня", "сейчас", "текущ", "дальше", "день"]
        let excludeKeywords = ["вод", "пил", "выпил", "мл", "литр", "гидратац", "рост", "масса тела", "похудел", "набрал вес", "измерен"]

        let hasWorkoutKeyword = workoutKeywords.contains { question.contains($0) }
        let hasExcludeKeyword = excludeKeywords.contains { question.contains($0) }
        return hasWorkoutKeyword && !hasExcludeKeyword
    }

    private func build(scope: AIContextScope, question: String, store: Store, now: Date) -> AIContextSelection {
        switch scope.category {
        case .chatMessages:
            return AIContextSelection(scope: scope, payloadJSON: nil, categories: [.chatMessages], clarification: nil)
        case .exerciseHistory:
            guard let id = scope.exerciseID, let exercise = Catalog.all.first(where: { $0.id == id }) else {
                return AIContextSelection(scope: nil, payloadJSON: nil, categories: [], clarification: "Уточни, пожалуйста, упражнение.")
            }
            return build(for: exercise.title, store: store, now: now)
        case .waterIntake:
            return build(for: "вода за \(periodLength(in: question, default: 30)) дней", store: store, now: now)
        case .bodyMeasurements:
            let term = scope.measurementKind == "height" ? "рост" : "вес"
            return build(for: "\(term) за \(periodLength(in: question, default: 30)) дней", store: store, now: now)
        case .weeklyInsights:
            return build(for: "сводка за неделю", store: store, now: now)
        }
    }

    /// Алиасы и разговорные названия упражнений по id из Catalog (в исходном написании, нормализуются при сравнении).
    private static let exerciseAliases: [String: [String]] = [
        "butterfly": ["бабочка", "бабочки", "бабочке", "бабочку", "баттерфляй", "пек дек", "пек-дек", "сведение рук"],
        "tbar": ["тяга т грифа", "тяга т-грифа", "тягу т грифа", "т гриф", "т-гриф", "т-грифа"],
        "shoulder": ["жим плеч", "жима плеч", "армейский жим", "жим над головой", "жим сидя"],
        "curlleg": ["сгибание ног", "сгибания ног", "сгибаний ног", "лег курл", "leg curl"],
        "extendleg": ["разгибание ног", "разгибания ног", "разгибаний ног", "лег экстеншн", "leg extension"],
        "hammer": ["молотки", "молотков", "молоток", "молотками"],
        "triceps": ["трицепс", "трицепса", "трицепс в блоке", "трицепса в блоке", "трицепс блок"],
        "hammerpress": ["хаммер", "хаммера", "хаммере", "хаммеру", "жим груди", "жим груди в хаммере", "жим груди хаммер", "жим в хаммере", "хаммер жим", "hammer press"],
        "pullup": ["подтягивания", "подтягивание", "подтягиваний", "подтягивания на турнике", "турник", "турнике", "подтяг"],
        "raises": ["махи", "махи плечами", "махи в стороны", "махи гантелями", "махов"],
        "hack": ["гакк", "гакка", "гакке", "гакку", "гак", "хак", "хака", "хакк", "хакке", "хаку", "жим в гакке", "жим ногами", "жим ногам", "hack squat"],
        "cablebiceps": ["бицепс в блоке", "бицепса в блоке", "бицепс блок", "бицепс на блоке"],
        "incline": ["жим под наклоном", "жима под наклоном", "наклонный жим", "жим на наклонной", "наклонный"],
        "pulldown": ["тяга вертикального блока", "тяга верхнего блока", "верхний блок", "вертикальный блок", "тяга блока"],
        "seatedbiceps": ["бицепс сидя", "бицепса сидя", "бицепс сидя на скамье"]
    ]

    /// Общие слова, которые не должны сами по себе выбирать упражнение (стеммируются при использовании).
    private static let genericExerciseWords = [
        "вес", "подход", "подходы", "упражнен", "упражнение", "тренировк", "тренировка", "программ", "план",
        "сегодня", "сейчас", "текущий", "дальше", "день", "дней", "дня", "неделю", "месяц", "история", "прогресс",
        "менялся", "менялась", "делать", "делаю", "сколько", "мой", "моя", "мои", "моей", "моем", "рабочий",
        "блок", "блоке", "блока", "ноги", "ногах", "руки", "спина", "грудь", "плечи", "наклоном", "сидя", "лежа",
        "вертикального", "стороны", "плечами", "гантелей", "гантелями", "над", "головой", "как", "какой", "какие",
        "правильно", "разминаться", "разминка"
    ]

    private static func exercisePhrases(_ exercise: Exercise) -> [String] {
        let aliases = exerciseAliases[exercise.id] ?? []
        return ([exercise.title, exercise.id] + aliases)
            .map { normalize($0) }
            .filter { !$0.isEmpty }
    }

    private func matchingExercises(in question: String) -> [Exercise] {
        let normalizedQuestion = Self.normalize(question)

        // В разговорном запросе «жим ногами» в приложении подразумевается гакк.
        // Название отдельного упражнения «Жим ногами» иначе создаёт неоднозначность.
        if normalizedQuestion == "жим ногами" || normalizedQuestion == "жим ногам" {
            return Catalog.all.filter { $0.id == "hack" }
        }

        // Step 1: целые фразы (название, id, алиасы) на границах слов.
        // "жим" сам по себе не совпадает с "Жим в гакке": короткие подстроки не используются.
        let padded = " \(normalizedQuestion) "
        let phraseMatches = Catalog.all.filter { exercise in
            Self.exercisePhrases(exercise).contains { padded.contains(" \($0) ") }
        }
        if !phraseMatches.isEmpty { return phraseMatches }

        // Step 2: отдельные слова, совпадающие со словом в названии (после стемминга).
        // Слова короче 4 букв учитываются только если вопрос состоит из одного слова (например, «жим»).
        let tokens = normalizedQuestion.split(separator: " ").map { stemRussian(String($0)) }
        let isSingleWord = tokens.count == 1
        let genericStems = Set(Self.genericExerciseWords.map { stemRussian($0) })
        let usefulStems = tokens.filter { stem in
            guard !genericStems.contains(stem) else { return false }
            return stem.count >= 4 || (isSingleWord && stem.count >= 3)
        }
        guard !usefulStems.isEmpty else { return [] }

        return Catalog.all.filter { exercise in
            let titleStems = Self.normalize(exercise.title).split(separator: " ").map { stemRussian(String($0)) }
            return usefulStems.contains { titleStems.contains($0) }
        }
    }

    private func levenshteinDistance(_ a: String, _ b: String) -> Int {

        let aChars = Array(a)
        let bChars = Array(b)
        var dp = [[Int]](repeating: [Int](repeating: 0, count: bChars.count + 1), count: aChars.count + 1)
        for i in 0...aChars.count { dp[i][0] = i }
        for j in 0...bChars.count { dp[0][j] = j }
        for i in 1...aChars.count {
            for j in 1...bChars.count {
                let cost = aChars[i-1] == bChars[j-1] ? 0 : 1
                dp[i][j] = min(
                    dp[i-1][j] + 1,      // deletion
                    dp[i][j-1] + 1,      // insertion
                    dp[i-1][j-1] + cost  // substitution
                )
            }
        }
        return dp[aChars.count][bChars.count]
    }

    private func stemRussian(_ word: String) -> String {
        let lower = word.lowercased()
        if lower.hasSuffix("ие") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ия") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ье") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ья") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ой") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ей") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ые") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ие") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ию") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ии") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ие") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ая") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ое") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ее") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ой") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ый") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ий") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ую") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ию") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ия") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ям") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ья") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ье") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ие") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ов") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ев") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ам") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ем") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ом") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ах") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ях") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ой") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ей") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ую") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("юю") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ая") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("яя") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ой") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ее") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("ую") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("юю") { return String(lower.dropLast(2)) }
        if lower.hasSuffix("а") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("я") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("о") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("е") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("и") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("ы") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("у") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("ю") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("ь") { return String(lower.dropLast(1)) }
        if lower.hasSuffix("ъ") { return String(lower.dropLast(1)) }
        return lower
    }

    private func selection<T: Encodable>(scope: AIContextScope, payload: T, category: AIDataCategory, clarification: String?) -> AIContextSelection {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(payload), data.count <= AIConfiguration.maximumPromptCharacters * 4,
              let text = String(data: data, encoding: .utf8) else {
            return AIContextSelection(scope: scope, payloadJSON: nil, categories: [category], clarification: "Эти данные пока не помещаются в безопасный размер запроса. Уточни период.")
        }
        return AIContextSelection(scope: scope, payloadJSON: text, categories: [category], clarification: clarification)
    }

    private func periodLength(in question: String, default defaultValue: Int) -> Int {
        if question.contains("недел") || question.contains("7 дн") { return 7 }
        if question.contains("месяц") || question.contains("30 дн") { return 30 }
        let pattern = #"(?:за|последние)\s+(\d{1,2})\s+дн"#
        if let range = question.range(of: pattern, options: .regularExpression),
           let digits = question[range].split(whereSeparator: { !$0.isNumber }).last,
           let value = Int(digits) {
            return min(90, max(1, value))
        }
        return defaultValue
    }

    private func makePeriod(days: Int, endingAt now: Date) -> (start: Date, end: Date, label: String) {
        let today = calendar.startOfDay(for: now)
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: today) ?? today
        let end = calendar.date(byAdding: .day, value: 1, to: today) ?? now
        return (start, end, "\(dayString(start))–\(dayString(calendar.date(byAdding: .day, value: -1, to: end) ?? today))")
    }

    private func dayDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.date(from: value)
    }

    private func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func normalize(_ value: String) -> String {
        let folded = value.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "ru_RU"))
        return folded.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }).joined(separator: " ")
    }

    private func isFollowUp(_ question: String) -> Bool {
        ["почему", "подробнее", "подробней", "а если", "сравни", "и что", "а что"].contains(where: question.contains)
    }
}
