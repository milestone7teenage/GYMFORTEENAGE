import SwiftUI
import Charts
import UserNotifications
import UniformTypeIdentifiers
import UIKit
import Observation

struct SetLog: Codable, Identifiable { var id = UUID(); var weight = ""; var reps = ""; var skipped = false }
struct ExerciseLog: Codable, Identifiable { var id = UUID(); var slotID: String; var exerciseID: String; var actualID: String; var status = "pending"; var sets = [SetLog(), SetLog()] }
struct Session: Codable, Identifiable { var id = UUID(); var workoutID: String; var started = Date(); var current = 0; var exercises: [ExerciseLog] }
struct Record: Codable, Identifiable { var id = UUID(); var workoutID: String; var name: String; var date: Date; var exercises: [ExerciseLog] }
struct Measure: Codable, Identifiable { var id = UUID(); var kind: String; var value: Double; var date = Date() }
struct WaterDay: Codable, Identifiable { var id: String { day }; var day: String; var ml: Int }
struct Backup: Codable {
    private static let customWorkoutsKey = "__focusCustomWorkouts"
    private static let workoutLibraryKey = "__focusWorkoutLibrary"
    private static let activeSessionsKey = "__focusActiveWorkoutSessions"
    private enum CodingKeys: String, CodingKey {
        case formatIdentifier, version, records, measures, water, session
        case instructions, reminders, creatineLog, creatineReminder, creatineHour
    }
    var formatIdentifier: String? = "focus-backup"; var version = 1; var records: [Record]; var measures: [Measure]; var water: [WaterDay]; var session: Session?; var activeSessions: [String: Session] = [:]; var instructions: [String:String]; var reminders: Bool; var creatineLog: [String: Bool]? = [:]; var creatineReminder: Bool? = false; var creatineHour: Int? = 20; var customWorkouts: [CustomWorkout]? = []; var workoutOverrides: [String: CustomWorkout] = [:]; var customExercises: [CustomExercise] = []

    init(formatIdentifier: String? = "focus-backup", version: Int = 1, records: [Record], measures: [Measure], water: [WaterDay], session: Session?, activeSessions: [String: Session] = [:], instructions: [String:String], reminders: Bool, creatineLog: [String: Bool]? = [:], creatineReminder: Bool? = false, creatineHour: Int? = 20, customWorkouts: [CustomWorkout]? = [], workoutOverrides: [String: CustomWorkout] = [:], customExercises: [CustomExercise] = []) {
        self.formatIdentifier = formatIdentifier; self.version = version; self.records = records; self.measures = measures; self.water = water; self.session = session; self.activeSessions = activeSessions; self.instructions = instructions; self.reminders = reminders; self.creatineLog = creatineLog; self.creatineReminder = creatineReminder; self.creatineHour = creatineHour; self.customWorkouts = customWorkouts; self.workoutOverrides = workoutOverrides; self.customExercises = customExercises
    }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        formatIdentifier = try c.decodeIfPresent(String.self, forKey: .formatIdentifier); version = try c.decode(Int.self, forKey: .version); records = try c.decode([Record].self, forKey: .records); measures = try c.decode([Measure].self, forKey: .measures); water = try c.decode([WaterDay].self, forKey: .water); session = try c.decodeIfPresent(Session.self, forKey: .session); instructions = try c.decode([String:String].self, forKey: .instructions); reminders = try c.decode(Bool.self, forKey: .reminders); creatineLog = try c.decodeIfPresent([String:Bool].self, forKey: .creatineLog); creatineReminder = try c.decodeIfPresent(Bool.self, forKey: .creatineReminder); creatineHour = try c.decodeIfPresent(Int.self, forKey: .creatineHour)
        if let encoded = instructions[Self.activeSessionsKey] {
            guard let data = encoded.data(using: .utf8), let decoded = try? JSONDecoder().decode([String: Session].self, from: data) else {
                throw DecodingError.dataCorruptedError(forKey: .instructions, in: c, debugDescription: "Повреждено сохранение активных тренировок")
            }
            activeSessions = decoded
        } else { activeSessions = [:] }
        if let session { activeSessions[session.workoutID] = session }
        if let encoded = instructions[Self.workoutLibraryKey] {
            guard let data = encoded.data(using: .utf8), let library = try? JSONDecoder().decode(WorkoutLibraryState.self, from: data) else {
                throw DecodingError.dataCorruptedError(forKey: .instructions, in: c, debugDescription: "Повреждена библиотека тренировок")
            }
            customWorkouts = library.customWorkouts; workoutOverrides = library.overrides; customExercises = library.customExercises
        } else if let encoded = instructions[Self.customWorkoutsKey] {
            guard let data = encoded.data(using: .utf8), let legacyWorkouts = try? JSONDecoder().decode([CustomWorkout].self, from: data) else {
                throw DecodingError.dataCorruptedError(forKey: .instructions, in: c, debugDescription: "Повреждены старые пользовательские тренировки")
            }
            customWorkouts = legacyWorkouts.map(WorkoutLibraryState.normalized); workoutOverrides = [:]; customExercises = []
        } else { customWorkouts = []; workoutOverrides = [:]; customExercises = [] }
    }
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(formatIdentifier, forKey: .formatIdentifier)
        try c.encode(version, forKey: .version)
        try c.encode(records, forKey: .records)
        try c.encode(measures, forKey: .measures)
        try c.encode(water, forKey: .water)
        try c.encodeIfPresent(session, forKey: .session)

        var exportedInstructions = instructions
        exportedInstructions.removeValue(forKey: Self.customWorkoutsKey)
        exportedInstructions.removeValue(forKey: Self.workoutLibraryKey)
        exportedInstructions.removeValue(forKey: Self.activeSessionsKey)
        if let customWorkouts, !customWorkouts.isEmpty || !workoutOverrides.isEmpty || !customExercises.isEmpty {
            let data = try JSONEncoder().encode(WorkoutLibraryState(customWorkouts: customWorkouts, overrides: workoutOverrides, customExercises: customExercises))
            exportedInstructions[Self.workoutLibraryKey] = String(decoding: data, as: UTF8.self)
        }
        var archivedSessions = activeSessions
        if let session { archivedSessions.removeValue(forKey: session.workoutID) }
        if !archivedSessions.isEmpty {
            let data = try JSONEncoder().encode(archivedSessions)
            exportedInstructions[Self.activeSessionsKey] = String(decoding: data, as: UTF8.self)
        }
        try c.encode(exportedInstructions, forKey: .instructions)
        try c.encode(reminders, forKey: .reminders)
        try c.encodeIfPresent(creatineLog, forKey: .creatineLog)
        try c.encodeIfPresent(creatineReminder, forKey: .creatineReminder)
        try c.encodeIfPresent(creatineHour, forKey: .creatineHour)
    }
}

struct WorkoutLibraryState: Codable {
    var customWorkouts: [CustomWorkout]; var overrides: [String: CustomWorkout]; var customExercises: [CustomExercise] = []
    enum CodingKeys: String, CodingKey { case customWorkouts, overrides, customExercises }
    init(customWorkouts: [CustomWorkout], overrides: [String: CustomWorkout], customExercises: [CustomExercise] = []) { self.customWorkouts = customWorkouts; self.overrides = overrides; self.customExercises = customExercises }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        customWorkouts = (try c.decodeIfPresent([CustomWorkout].self, forKey: .customWorkouts) ?? []).map(Self.normalized)
        overrides = (try c.decodeIfPresent([String: CustomWorkout].self, forKey: .overrides) ?? [:]).mapValues(Self.normalized)
        customExercises = try c.decodeIfPresent([CustomExercise].self, forKey: .customExercises) ?? []
    }
    static func normalized(_ workout: CustomWorkout) -> CustomWorkout {
        var result = workout
        var seen = Set<UUID>()
        for index in result.exercises.indices {
            if !seen.insert(result.exercises[index].id).inserted { result.exercises[index].id = UUID() }
        }
        return result
    }
}
struct CustomExercise: Codable, Identifiable, Equatable {
    var id: UUID = UUID(); var sourceID: String?; var name: String; var muscleGroup: String; var technique: String = ""; var sets: Int = 3; var reps: String = "8–12"; var imageData: Data? = nil
    init(id: UUID = UUID(), sourceID: String? = nil, name: String, muscleGroup: String, technique: String = "", sets: Int = 3, reps: String = "8–12", imageData: Data? = nil) { self.id=id; self.sourceID=sourceID; self.name=name; self.muscleGroup=muscleGroup; self.technique=technique; self.sets=sets; self.reps=reps; self.imageData=imageData }
    enum CodingKeys: String, CodingKey { case id, sourceID, name, muscleGroup, technique, sets, reps, imageData }
    init(from decoder: Decoder) throws { let c=try decoder.container(keyedBy: CodingKeys.self); id=try c.decodeIfPresent(UUID.self,forKey:.id) ?? UUID(); sourceID=try c.decodeIfPresent(String.self,forKey:.sourceID); name=try c.decode(String.self,forKey:.name); muscleGroup=try c.decodeIfPresent(String.self,forKey:.muscleGroup) ?? ""; technique=try c.decodeIfPresent(String.self,forKey:.technique) ?? ""; sets=try c.decodeIfPresent(Int.self,forKey:.sets) ?? 3; reps=try c.decodeIfPresent(String.self,forKey:.reps) ?? "8–12"; imageData=try c.decodeIfPresent(Data.self,forKey:.imageData) }
}
struct CustomWorkout: Codable, Identifiable, Equatable {
    var id: UUID = UUID(); var sourceID: String?; var name: String; var description: String = ""; var icon: String = "dumbbell.fill"; var exercises: [CustomExercise] = []
    init(id: UUID = UUID(), sourceID: String? = nil, name: String, description: String = "", icon: String = "dumbbell.fill", exercises: [CustomExercise] = []) { self.id=id; self.sourceID=sourceID; self.name=name; self.description=description; self.icon=icon; self.exercises=exercises }
    enum CodingKeys: String, CodingKey { case id, sourceID, name, description, icon, exercises }
    init(from decoder: Decoder) throws { let c=try decoder.container(keyedBy:CodingKeys.self); id=try c.decodeIfPresent(UUID.self,forKey:.id) ?? UUID(); sourceID=try c.decodeIfPresent(String.self,forKey:.sourceID); name=try c.decode(String.self,forKey:.name); description=try c.decodeIfPresent(String.self,forKey:.description) ?? ""; icon=try c.decodeIfPresent(String.self,forKey:.icon) ?? "dumbbell.fill"; exercises=try c.decodeIfPresent([CustomExercise].self,forKey:.exercises) ?? [] }
}

struct Exercise: Identifiable {
    let id: String
    let title: String
    let image: String
    let muscleGroup: String
    let technique: String
    let imageData: Data?
    let slotID: String

    init(id: String, title: String, image: String, muscleGroup: String, technique: String = "", imageData: Data? = nil, slotID: String? = nil) {
        self.id = id
        self.title = title
        self.image = image
        self.muscleGroup = muscleGroup
        self.technique = technique
        self.imageData = imageData
        self.slotID = slotID ?? id
    }
}
struct Training: Identifiable { let id: String; let title: String; let exercises: [Exercise] }
enum Catalog {
 static let all: [Exercise] = [
 .init(id:"butterfly",title:"Бабочка",image:"Бабочка",muscleGroup:"грудь"), .init(id:"tbar",title:"Тяга Т-грифа",image:"Тяга Т-Грифа",muscleGroup:"спина"), .init(id:"shoulder",title:"Жим плеч",image:"Жим плеч",muscleGroup:"плечи"), .init(id:"curlleg",title:"Сгибание ног",image:"Сгибание ног",muscleGroup:"ноги"), .init(id:"extendleg",title:"Разгибание ног",image:"Разгибание ног",muscleGroup:"ноги"), .init(id:"hammer",title:"Молотки",image:"Молотки",muscleGroup:"руки"), .init(id:"triceps",title:"Трицепс в блоке",image:"Трицепс в блоке",muscleGroup:"руки"), .init(id:"hammerpress",title:"Жим груди в Хаммере",image:"Жим груди в Хаммере",muscleGroup:"грудь"), .init(id:"pullup",title:"Подтягивания",image:"Подтягивания",muscleGroup:"спина"), .init(id:"raises",title:"Махи плечами",image:"Махи плечами",muscleGroup:"плечи"), .init(id:"hack",title:"Жим в гакке",image:"Жим в гакке",muscleGroup:"ноги"), .init(id:"cablebiceps",title:"Бицепс в блоке",image:"Бицепс в блоке",muscleGroup:"руки"), .init(id:"incline",title:"Жим под наклоном",image:"Жим под наклоном",muscleGroup:"грудь"), .init(id:"pulldown",title:"Тяга вертикального блока",image:"Тяга вертикального блока",muscleGroup:"спина"), .init(id:"seatedbiceps",title:"Бицепс сидя",image:"Бицепс сидя",muscleGroup:"руки"), .init(id:"gobletsquat",title:"Приседания с гантелью",image:"Приседания с гантелью",muscleGroup:"ноги"), .init(id:"pushup",title:"Отжимания",image:"Отжимания",muscleGroup:"грудь"), .init(id:"dbrow",title:"Тяга гантели в наклоне",image:"Тяга гантели в наклоне",muscleGroup:"спина"), .init(id:"rdl",title:"Румынская тяга",image:"Румынская тяга",muscleGroup:"ноги"), .init(id:"plank",title:"Планка",image:"Планка",muscleGroup:"кор"), .init(id:"legpress",title:"Жим ногами",image:"Жим ногами",muscleGroup:"ноги"), .init(id:"benchpress",title:"Жим штанги лёжа",image:"Жим штанги лёжа",muscleGroup:"грудь"), .init(id:"ropepushdown",title:"Трицепс с канатом",image:"Трицепс с канатом",muscleGroup:"руки"), .init(id:"backsquat",title:"Приседания со штангой",image:"Приседания со штангой",muscleGroup:"ноги")]
 static func e(_ id:String)->Exercise { all.first{$0.id == id} ?? Exercise(id:id,title:id,image:"",muscleGroup:"упражнение",technique:TechniqueGuide.instruction(for:id)) }
 static let workouts: [Training] = [
 .init(id:"w1",title:"Вторник",exercises:["butterfly","tbar","shoulder","curlleg","extendleg","hammer","triceps"].map(e)),
 .init(id:"w2",title:"Четверг",exercises:["hammerpress","pullup","raises","hack","cablebiceps","triceps"].map(e)),
 .init(id:"w3",title:"Суббота",exercises:["incline","pulldown","shoulder","curlleg","extendleg","seatedbiceps","triceps"].map(e))]
}

@MainActor @Observable final class Store {
 var records:[Record]=[]; var measures:[Measure]=[]; var water:[WaterDay]=[]; var session:Session?; var activeSessions:[String:Session]=[:]; var instructions:[String:String]=[:]; var reminders=false; var creatineLog:[String:Bool]=[:]; var creatineReminder=false; var creatineHour=20; var customWorkouts:[CustomWorkout]=[]; var workoutOverrides:[String:CustomWorkout]=[:]; var customExercises:[CustomExercise]=[]; var error:String?
 private let url:URL; private var persistenceAvailable=true
 init(fileURL:URL? = nil){ let base=FileManager.default.urls(for:.applicationSupportDirectory,in:.userDomainMask)[0]; try? FileManager.default.createDirectory(at:base,withIntermediateDirectories:true); url=fileURL ?? base.appendingPathComponent("gym-data.json"); load(); if error == nil { rollWater() } }
 var today:String { Self.dayKey(Date()) }
 static func dayKey(_ date:Date)->String { let f=DateFormatter(); f.calendar=Calendar.current; f.timeZone = .current; f.dateFormat="yyyy-MM-dd"; return f.string(from:date) }
 var todayML:Int { water.first{$0.day==today}?.ml ?? 0 }
 var todayCreatine:Bool { creatineLog[today] ?? false }
 func creatineToggle(){ creatineLog[today] = !(creatineLog[today] ?? false); save() }
  func save(){ guard persistenceAvailable else { self.error="Локальный файл повреждён; сохранение заблокировано, чтобы не затереть исходные данные"; return }; if let session { activeSessions[session.workoutID] = session }; do { let b=Backup(records:records,measures:measures,water:water,session:session,activeSessions:activeSessions,instructions:instructions,reminders:reminders,creatineLog:creatineLog,creatineReminder:creatineReminder,creatineHour:creatineHour,customWorkouts:customWorkouts,workoutOverrides:workoutOverrides,customExercises:customExercises); let data=try JSONEncoder.pretty.encode(b); try data.write(to:url,options:.atomic) } catch { self.error="Не удалось сохранить данные: \(error.localizedDescription)" } }
  func load(){ guard let d=try? Data(contentsOf:url) else{return}; do { let b=try JSONDecoder.iso.decode(Backup.self,from:d); try BackupValidator.validate(b); records=b.records;measures=b.measures;water=b.water;session=b.session;activeSessions=b.activeSessions;instructions=b.instructions;reminders=b.reminders;creatineLog=b.creatineLog ?? [:];creatineReminder=b.creatineReminder ?? false;creatineHour=b.creatineHour ?? 20;customWorkouts=b.customWorkouts ?? [];workoutOverrides=b.workoutOverrides;customExercises=b.customExercises } catch { persistenceAvailable=false; self.error="Не удалось прочитать локальные данные: \(error.localizedDescription)" } }
  var editableWorkouts: [CustomWorkout] { Catalog.workouts.enumerated().map { index, training in workoutOverrides[training.id] ?? CustomWorkout(id: Self.builtinIDs[index], sourceID: training.id, name: training.title, icon: Self.builtinIcons[index], exercises: training.exercises.map { exercise in CustomExercise(id: Self.stableUUID(for: "builtin|\(training.id)|\(exercise.id)"), sourceID: exercise.id, name: exercise.title, muscleGroup: exercise.muscleGroup, technique: TechniqueGuide.instruction(for: exercise.id)) }) } + customWorkouts }
  var trainingWorkouts: [Training] { editableWorkouts.map { workout in
      let workoutID = workout.sourceID ?? "custom-workout-\(workout.id.uuidString)"
      let exercises = workout.exercises.map { item in
          Exercise(id: item.sourceID ?? "custom-\(item.id.uuidString)", title: item.name, image: Catalog.all.first(where: { $0.id == item.sourceID })?.image ?? "", muscleGroup: item.muscleGroup, technique: item.technique, imageData: item.imageData, slotID: "\(workoutID)-\(item.id.uuidString)")
      }
      return Training(id: workoutID, title: workout.name, exercises: exercises)
  } }
  func trainingWorkout(id: String) -> Training? { trainingWorkouts.first { $0.id == id } }
  func exercise(_ id: String, workoutID: String? = nil) -> Exercise {
      func model(_ item: CustomExercise) -> Exercise {
          Exercise(id: id, title: item.name, image: Catalog.all.first(where: { $0.id == item.sourceID })?.image ?? "", muscleGroup: item.muscleGroup, technique: item.technique, imageData: item.imageData)
      }
      let plans = editableWorkouts
      if let workoutID, let plan = plans.first(where: { ($0.sourceID ?? "custom-workout-\($0.id.uuidString)") == workoutID }),
         let item = plan.exercises.first(where: { ($0.sourceID ?? "custom-\($0.id.uuidString)") == id }) {
          return model(item)
      }
      if let item = customExercises.first(where: { $0.sourceID == id || "custom-\($0.id.uuidString)" == id }) { return model(item) }
      if let item = Catalog.all.first(where: { $0.id == id }) { return Exercise(id: item.id, title: item.title, image: item.image, muscleGroup: item.muscleGroup, technique: TechniqueGuide.instruction(for: item.id)) }
      if let item = plans.flatMap(\.exercises).first(where: { $0.sourceID == id || "custom-\($0.id.uuidString)" == id }) { return model(item) }
      return Catalog.e(id)
  }
  private func exerciseInstructionKey(for entry: ExerciseLog, workoutID: String) -> String {
      "__focusExerciseInstruction|\(workoutID)|\(entry.slotID)|\(entry.exerciseID)"
  }
  func exerciseInstruction(for entry: ExerciseLog, workoutID: String) -> String? {
      instructions[exerciseInstructionKey(for: entry, workoutID: workoutID)] ?? instructions[entry.exerciseID]
  }
  func setExerciseInstruction(_ value: String, for entry: ExerciseLog, workoutID: String) {
      instructions[exerciseInstructionKey(for: entry, workoutID: workoutID)] = value
      save()
  }
  func saveWorkout(_ workout: CustomWorkout) {
      var value = workout
      let name = value.name.trimmingCharacters(in: .whitespacesAndNewlines)
      guard !name.isEmpty else { return }
      value.name = name
      if let sourceID = value.sourceID {
          guard let index = Catalog.workouts.firstIndex(where: { $0.id == sourceID }) else { return }
          value.id = Self.builtinIDs[index]
          var seen = Set<UUID>()
          for index in value.exercises.indices {
              if !seen.insert(value.exercises[index].id).inserted { value.exercises[index].id = UUID() }
          }
          workoutOverrides[sourceID] = value
          // Reconcile the in-progress workout at the moment its plan changes.
          // Exercise slot IDs can change when an item is replaced, so map by the
          // stable position as a fallback and keep the existing log (sets/status).
          let updatedWorkout = trainingWorkout(id: sourceID)
          if let updatedWorkout {
              if let active = session, active.workoutID == sourceID {
                  session = Self.reconciled(active, with: updatedWorkout)
              }
              if let active = activeSessions[sourceID] {
                  activeSessions[sourceID] = Self.reconciled(active, with: updatedWorkout)
              }
          }
      } else {
          if Self.builtinIDs.contains(value.id) { value.id = UUID() }
          var seen = Set<UUID>()
          for index in value.exercises.indices {
              if !seen.insert(value.exercises[index].id).inserted { value.exercises[index].id = UUID() }
          }
          if let index = customWorkouts.firstIndex(where: { $0.id == value.id }) { customWorkouts[index] = value }
          else { customWorkouts.append(value) }
      }
      save()
  }
  private static func reconciled(_ session: Session, with workout: Training) -> Session {
      var result = session
      let currentExerciseLogID = session.exercises.indices.contains(session.current)
          ? session.exercises[session.current].id
          : nil
      var used = Set<UUID>()
      result.exercises = workout.exercises.enumerated().map { index, exercise in
          let match = session.exercises.first(where: { $0.slotID == exercise.slotID && !used.contains($0.id) })
              ?? (session.exercises.indices.contains(index) && !used.contains(session.exercises[index].id) ? session.exercises[index] : nil)
              ?? session.exercises.first(where: { $0.exerciseID == exercise.id && !used.contains($0.id) })
          guard var entry = match else {
              return ExerciseLog(slotID: exercise.slotID, exerciseID: exercise.id, actualID: exercise.id)
          }
          used.insert(entry.id)
          let previousExerciseID = entry.exerciseID
          entry.slotID = exercise.slotID
          entry.exerciseID = exercise.id
          if entry.actualID == previousExerciseID { entry.actualID = exercise.id }
          return entry
      }
      if let currentExerciseLogID,
         let updatedIndex = result.exercises.firstIndex(where: { $0.id == currentExerciseLogID }) {
          result.current = updatedIndex
      } else {
          result.current = result.exercises.isEmpty ? 0 : min(max(session.current, 0), result.exercises.count - 1)
      }
      return result
  }
  private static func stableUUID(for value: String) -> UUID {
      var first: UInt64 = 14_695_981_039_346_656_037
      var second: UInt64 = 1_099_511_628_211
      for byte in value.utf8 {
          first = (first ^ UInt64(byte)) &* 1_099_511_628_211
          second = (second ^ UInt64(byte &+ 0x9d)) &* 14_029_467_366_897_019_727
      }
      let hex = Array(String(format: "%016llx%016llx", first, second))
      let uuid = "\(String(hex[0..<8]))-\(String(hex[8..<12]))-\(String(hex[12..<16]))-\(String(hex[16..<20]))-\(String(hex[20..<32]))"
      return UUID(uuidString: uuid)!
  }
  func saveExercise(_ exercise: CustomExercise) { if let i=customExercises.firstIndex(where:{$0.id==exercise.id}) { customExercises[i]=exercise } else { customExercises.append(exercise) }; save() }
  nonisolated static let builtinIDs = [UUID(uuidString:"00000000-0000-0000-0000-000000000001")!, UUID(uuidString:"00000000-0000-0000-0000-000000000002")!, UUID(uuidString:"00000000-0000-0000-0000-000000000003")!]
  static let builtinIcons = ["bolt.fill", "flame.fill", "sparkles"]
  func rollWater(){ let cutoff=Calendar.current.date(byAdding:.day,value:-6,to:Calendar.current.startOfDay(for:Date())) ?? Date(); water=water.filter{ guard let d=Self.parseDay($0.day) else{return false}; return d>=cutoff }; if !water.contains(where:{$0.day==today}){water.append(.init(day:today,ml:0))};save() }
  func rollCreatine(){ let today=Self.dayKey(Date()); if creatineLog[today] == nil { creatineLog[today] = false }; save() }
  nonisolated static func parseDay(_ s:String)->Date? { let f=DateFormatter();f.dateFormat="yyyy-MM-dd";f.timeZone = .current;return f.date(from:s) }
  func addWater(){ guard todayML<3000 else{return}; if let i=water.firstIndex(where:{$0.day==today}){water[i].ml=min(3000,water[i].ml+200)}; UIImpactFeedbackGenerator(style:.soft).impactOccurred();save() }
  func current(_ workout:Training)->Session { 
     let workout = trainingWorkout(id: workout.id) ?? workout
     let switchingWorkout = session?.workoutID != workout.id
     if let currentSession = session, currentSession.workoutID != workout.id {
       activeSessions[currentSession.workoutID] = currentSession
     }
     if switchingWorkout { session = activeSessions[workout.id] }
     if var active = session, active.workoutID == workout.id {
     var usedEntries = Set<UUID>()
     let updatedExercises = workout.exercises.enumerated().map { index, exercise -> ExerciseLog in
         let slotID = exercise.slotID
         let entryIndex = active.exercises.firstIndex(where: { $0.slotID == slotID && !usedEntries.contains($0.id) })
             ?? (active.exercises.indices.contains(index) && !usedEntries.contains(active.exercises[index].id) ? index : nil)
             ?? active.exercises.firstIndex(where: { $0.exerciseID == exercise.id && !usedEntries.contains($0.id) })
             ?? active.exercises.firstIndex(where: { $0.slotID == "\(workout.id)-\(index)" && !usedEntries.contains($0.id) })
         guard let entryIndex else {
           return ExerciseLog(slotID: slotID, exerciseID: exercise.id, actualID: exercise.id)
         }
         usedEntries.insert(active.exercises[entryIndex].id)
         var entry = active.exercises[entryIndex]
         let oldExerciseID = entry.exerciseID
         entry.slotID = slotID
         entry.exerciseID = exercise.id
         // Keep an in-session replacement, while following persistent plan changes
         // for entries that still point at their original exercise.
         if entry.actualID == oldExerciseID { entry.actualID = exercise.id }
         return entry
       }
     let previousCurrent = active.exercises.indices.contains(active.current) ? active.exercises[active.current] : nil
     let currentIndex: Int
     if updatedExercises.isEmpty { currentIndex = 0 }
     else if let previousCurrent,
             let preservedIndex = updatedExercises.firstIndex(where: { $0.slotID == previousCurrent.slotID })
                ?? updatedExercises.firstIndex(where: { $0.exerciseID == previousCurrent.exerciseID }) {
         currentIndex = preservedIndex
     } else { currentIndex = min(max(active.current, 0), updatedExercises.count - 1) }
       let changed = active.exercises.map(\.slotID) != updatedExercises.map(\.slotID)
         || zip(active.exercises, updatedExercises).contains { pair in
           pair.0.exerciseID != pair.1.exerciseID || pair.0.actualID != pair.1.actualID
         }
         || active.current != currentIndex
       if changed || switchingWorkout {
         active.exercises = updatedExercises
         active.current = currentIndex
         session = active
         save()
       }
       return active
     }
     let s=Session(workoutID:workout.id,exercises:workout.exercises.map{ExerciseLog(slotID:$0.slotID,exerciseID:$0.id,actualID:$0.id)})
     session=s
     save()
     return s 
   }
  func mutate(_ body:(inout Session)->Void){ guard var s=session else{return};body(&s);session=s;save() }
  func finish(){ guard let s=session,let w=trainingWorkouts.first(where:{$0.id==s.workoutID}) else{return};records.insert(.init(workoutID:w.id,name:w.title,date:Date(),exercises:s.exercises),at:0);activeSessions.removeValue(forKey:s.workoutID);session=nil;save() }
  func recoverExercise(at index:Int){ guard let s=session, index>=0, index<s.exercises.count, s.exercises[index].status=="skipped" else { return }; mutate { state in state.exercises[index].status="pending"; state.current=index } }
 func recoverSkipped(){ guard let s=session, let idx=s.exercises.firstIndex(where:{$0.status=="skipped"}) else { return }; mutate { state in state.exercises[idx].status="pending"; state.current=idx } }
  /// Возвращает историю выполнений упражнения: пары (рекорд, лог упражнения из него), от newer к older.
  func exerciseHistory(for exerciseID: String) -> [(record: Record, log: ExerciseLog)] {
      records
          .compactMap { record in
              guard let log = record.exercises.first(where: { $0.exerciseID == exerciseID || $0.actualID == exerciseID }),
                    log.status != "skipped" else { return nil }
              let working = log.sets.filter { !$0.skipped && !$0.weight.isEmpty && !$0.reps.isEmpty && Int($0.reps) != nil }
              guard !working.isEmpty else { return nil }
              return (record, log)
          }
          .sorted { $0.record.date > $1.record.date }
  }
  var totalTonnage:Double { records.reduce(0){$0+Metrics.tonnage($1.exercises)} }
  var completedSets:Int { records.reduce(0){$0+Metrics.completedSets($1.exercises)} }

  var hasRealActiveWorkout: Bool {
      guard let session = session else { return false }
      let hasRecordedSets = session.exercises.contains { exercise in
          exercise.sets.contains { set in !set.skipped && !set.weight.isEmpty && !set.reps.isEmpty }
      }
      let hasSkippedExercises = session.exercises.contains { $0.status == "skipped" }
      return hasRecordedSets || hasSkippedExercises
  }
  func hasRealActiveWorkout(for workoutID: String) -> Bool {
      guard let active = activeSessions[workoutID] ?? (session?.workoutID == workoutID ? session : nil) else { return false }
      let hasRecordedSets = active.exercises.contains { $0.sets.contains { !$0.skipped && !$0.weight.isEmpty && !$0.reps.isEmpty } }
      return hasRecordedSets || active.exercises.contains { $0.status == "skipped" }
  }
   func export()->URL? { if let session { activeSessions[session.workoutID] = session }; let b=Backup(records:records,measures:measures,water:water,session:session,activeSessions:activeSessions,instructions:instructions,reminders:reminders,creatineLog:creatineLog,creatineReminder:creatineReminder,creatineHour:creatineHour,customWorkouts:customWorkouts,workoutOverrides:workoutOverrides,customExercises:customExercises);guard let d=try? JSONEncoder.pretty.encode(b) else{return nil};let u=FileManager.default.temporaryDirectory.appendingPathComponent("Focus-Backup.json");try? d.write(to:u,options:.atomic);return u }
  func restore(_ data:Data) throws { guard data.count <= 20*1024*1024 else { throw NSError(domain:"FocusBackup",code:3,userInfo:[NSLocalizedDescriptionKey:"Файл резервной копии слишком большой"])}; let b=try JSONDecoder.iso.decode(Backup.self,from:data);try BackupValidator.validate(b);let encoded=try JSONEncoder.pretty.encode(b);try encoded.write(to:url,options:.atomic);persistenceAvailable=true;records=b.records;measures=b.measures;water=b.water;session=b.session;activeSessions=b.activeSessions;instructions=b.instructions;reminders=b.reminders;creatineLog=b.creatineLog ?? [:];creatineReminder=b.creatineReminder ?? false;creatineHour=b.creatineHour ?? 20;customWorkouts=b.customWorkouts ?? [];workoutOverrides=b.workoutOverrides;customExercises=b.customExercises }
  func clear(){records=[];measures=[];water=[];session=nil;activeSessions=[:];instructions=[:];reminders=false;creatineLog=[:];creatineReminder=false;customWorkouts=[];workoutOverrides=[:];customExercises=[];UNUserNotificationCenter.current().removeAllPendingNotificationRequests();save()}
  func schedule() async { if reminders { let center=UNUserNotificationCenter.current();let ok=(try? await center.requestAuthorization(options:[.alert,.sound])) ?? false;guard ok else{return};center.removePendingNotificationRequests(withIdentifiers:(0...7).map{"water-\($0)"});for (n,h) in ReminderSchedule.hours.enumerated(){var c=DateComponents();c.hour=h;let req=UNNotificationRequest(identifier:"water-\(n)",content:{let x=UNMutableNotificationContent();x.title="Время выпить воды";x.body="Небольшая пауза для воды";return x}(),trigger:UNCalendarNotificationTrigger(dateMatching:c,repeats:true));try? await center.add(req)} } else {UNUserNotificationCenter.current().removeAllPendingNotificationRequests()} }
   func scheduleAll() async { await schedule(); await scheduleCreatine() }
   func scheduleCreatine() async { if creatineReminder { let center=UNUserNotificationCenter.current();let ok=(try? await center.requestAuthorization(options:[.alert,.sound])) ?? false;guard ok else{return};center.removePendingNotificationRequests(withIdentifiers:["creatine-daily"]);var c=DateComponents();c.hour=creatineHour;let req=UNNotificationRequest(identifier:"creatine-daily",content:{let x=UNMutableNotificationContent();x.title="Креатин";x.body="НАДО ВЫПИТЬ КРЕАТИН";return x}(),trigger:UNCalendarNotificationTrigger(dateMatching:c,repeats:true));try? await center.add(req)} else {UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers:["creatine-daily"])} }
}
enum BackupValidator {
  static func validate(_ b:Backup) throws {
   func fail(_ text:String)->NSError { NSError(domain:"FocusBackup",code:1,userInfo:[NSLocalizedDescriptionKey:text]) }
   guard b.formatIdentifier == nil || ["focus-backup", "gymforteenage-backup"].contains(b.formatIdentifier ?? "") else { throw fail("Неизвестный формат резервной копии") }
  guard b.version == 1 else { throw fail("Версия резервной копии не поддерживается") }
  guard Set(b.records.map{$0.id}).count == b.records.count, Set(b.measures.map{$0.id}).count == b.measures.count, Set(b.records.flatMap{$0.exercises}.map{$0.id}).count == b.records.flatMap{$0.exercises}.count else { throw fail("Повторяющиеся идентификаторы") }
  guard Set(b.water.map{$0.day}).count == b.water.count, b.water.allSatisfy({(0...3000).contains($0.ml) && Store.parseDay($0.day) != nil}) else { throw fail("Неверные значения истории воды") }
  guard b.measures.allSatisfy({["weight","height"].contains($0.kind) && $0.value.isFinite && $0.value > 0}) else { throw fail("Неверные измерения") }
  for (day, _) in b.creatineLog ?? [:] { guard Store.parseDay(day) != nil else { throw fail("Неверный формат даты в логе креатина") } }
   let catalogWorkoutIDs = Set(Catalog.workouts.map(\.id))
   let builtinIDBySource = Dictionary(uniqueKeysWithValues: zip(Catalog.workouts.map(\.id), Store.builtinIDs))
   let customWorkouts = b.customWorkouts ?? []
   let allWorkouts = customWorkouts + Array(b.workoutOverrides.values)
   guard customWorkouts.allSatisfy({ $0.sourceID == nil }),
         Set(customWorkouts.map(\.id)).count == customWorkouts.count,
         Set(customWorkouts.map(\.id)).isDisjoint(with: Set(Store.builtinIDs)),
         b.workoutOverrides.allSatisfy({ entry in catalogWorkoutIDs.contains(entry.key) && entry.value.sourceID == entry.key && builtinIDBySource[entry.key].map { $0 == entry.value.id } == true }),
         allWorkouts.allSatisfy({ workout in Set(workout.exercises.map(\.id)).count == workout.exercises.count }) else {
       throw fail("Повреждена библиотека тренировок или повторяются идентификаторы")
   }
   let savedExercises = (b.customWorkouts ?? []).flatMap(\.exercises) + b.workoutOverrides.values.flatMap(\.exercises) + b.customExercises
   let historicalExerciseIDs = b.records.flatMap(\.exercises).flatMap { [$0.exerciseID, $0.actualID] }
       + (b.session?.exercises ?? []).flatMap { [$0.exerciseID, $0.actualID] }
       + b.activeSessions.values.flatMap(\.exercises).flatMap { [$0.exerciseID, $0.actualID] }
   let knownExerciseIDs = Set(Catalog.all.map(\.id) + savedExercises.flatMap { [$0.sourceID ?? "custom-\($0.id.uuidString)", "custom-\($0.id.uuidString)"] } + historicalExerciseIDs)
   let knownWorkoutIDs = Set(Catalog.workouts.map(\.id) + customWorkouts.map { "custom-workout-\($0.id.uuidString)" })
   for r in b.records { guard knownWorkoutIDs.contains(r.workoutID),r.exercises.allSatisfy({["pending","inProgress","completed","skipped"].contains($0.status)}) else { throw fail("Неизвестная тренировка") }; for e in r.exercises { guard knownExerciseIDs.contains(e.exerciseID),knownExerciseIDs.contains(e.actualID),["pending","inProgress","completed","skipped"].contains(e.status),e.sets.allSatisfy({($0.weight.isEmpty || Double($0.weight.replacingOccurrences(of:",",with:".")) != nil) && ($0.reps.isEmpty || Int($0.reps) != nil)}) else { throw fail("Повреждена запись упражнения") } } }
   func validSession(_ s: Session) -> Bool {
       let currentIndexIsValid = s.exercises.isEmpty ? s.current == 0 : (s.current >= 0 && s.current < s.exercises.count)
       return knownWorkoutIDs.contains(s.workoutID) && currentIndexIsValid
           && Set(s.exercises.map(\.slotID)).count == s.exercises.count
           && s.exercises.allSatisfy({ ex in knownExerciseIDs.contains(ex.exerciseID) && knownExerciseIDs.contains(ex.actualID) && ex.sets.count >= 2 })
   }
   if let s=b.session, !validSession(s) { throw fail("Повреждена активная тренировка") }
   guard b.activeSessions.allSatisfy({ entry in entry.key == entry.value.workoutID && validSession(entry.value) }) else { throw fail("Повреждена активная тренировка") }
 }
}
enum ReminderSchedule { static let hours = [9,11,13,15,17,19,21,23] }
enum Metrics {
 static func setTonnage(_ s:SetLog)->Double { guard !s.skipped,let w=Double(s.weight.replacingOccurrences(of:",",with:".")),let r=Double(s.reps),w>=0,r>0 else{return 0};return w*r }
 static func tonnage(_ exercises:[ExerciseLog])->Double { exercises.filter{$0.status != "skipped"}.flatMap{$0.sets}.reduce(0){$0+setTonnage($1)} }
 static func completedSets(_ exercises:[ExerciseLog])->Int { exercises.filter{$0.status != "skipped"}.flatMap{$0.sets}.filter{!$0.skipped && Int($0.reps) != nil}.count }
}
extension Date {
    static let ruLongFormatter: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMMM yyyy"; return f }()
    static let ruShortFormatter: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMM"; return f }()
    var ruLong: String { Date.ruLongFormatter.string(from: self) }
    var ruShort: String { Date.ruShortFormatter.string(from: self) }
}
extension JSONEncoder { static var pretty:JSONEncoder {let e=JSONEncoder();e.outputFormatting=[.prettyPrinted,.sortedKeys];e.dateEncodingStrategy = .iso8601;return e} }
extension JSONDecoder { static var iso:JSONDecoder {let d=JSONDecoder();d.dateDecodingStrategy = .iso8601;return d} }

@main struct FocusApp: App {
    @State private var store = Store()
    @State private var taskStore = TaskStore()
    @State private var taskNotificationManager = TaskNotificationManager.shared
    
    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store)
                .environment(taskStore)
                .task {
                    await store.scheduleAll()
                    while !Task.isCancelled {
                        try? await Task.sleep(for: .seconds(60))
                        if !store.water.contains(where: { $0.day == store.today }) {
                            store.rollWater()
                        }
                        store.rollCreatine()
                        taskStore.resetDailyCompletionStatus()
                    }
                }
                .onAppear {
                    setupNotificationDelegate()
                }
        }
    }
    
    private func setupNotificationDelegate() {
        let center = UNUserNotificationCenter.current()
        center.delegate = NotificationDelegate.shared
    }
}

class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                               willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        return [.banner, .sound]
    }
    
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                               didReceive response: UNNotificationResponse) async {
        let userInfo = response.notification.request.content.userInfo
        
        if let taskType = userInfo["taskType"] as? String,
           let taskIdString = userInfo["taskId"] as? String,
           let taskId = UUID(uuidString: taskIdString) {
            
            // Сохраняем информацию о нажатом уведомлении для обработки в UI
            let defaults = UserDefaults.standard
            defaults.set(taskType, forKey: "lastOpenedNotificationTaskType")
            defaults.set(taskIdString, forKey: "lastOpenedNotificationTaskId")
            
            // Для разовых задач удаляем оставшиеся уведомления
            if taskType == "oneTime" {
                Task { @MainActor in
                    TaskNotificationManager.shared.cancelOneTimeTaskNotifications(for: taskId)
                }
            }
            
            // Можно открыть соответствующее окно задач
            NotificationCenter.default.post(
                name: Notification.Name("TaskNotificationOpened"),
                object: nil,
                userInfo: ["taskType": taskType, "taskId": taskIdString]
            )
        }
    }
}

extension TaskNotificationManager {
    func cancelOneTimeTaskNotifications(for taskId: UUID) {
        let center = UNUserNotificationCenter.current()
        let identifiers = (0...11).map { "oneTime-\(taskId.uuidString)-\($0 * 5)" }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
}
struct RootView: View { var body: some View { PremiumRootView() } }
struct Card<Content:View>:View { @ViewBuilder var content:Content; var body:some View {content.padding(16).frame(maxWidth:.infinity,alignment:.leading).background(.background, in:RoundedRectangle(cornerRadius:22,style:.continuous)).overlay(RoundedRectangle(cornerRadius:22).stroke(.quaternary,lineWidth:1)).shadow(color:.black.opacity(0.04),radius:12,y:4)} }
struct HomeView:View { @Environment(Store.self) var store; @State private var showMeasure=false; @State private var kind="weight"; @State private var value=""; var body:some View { NavigationStack { ScrollView { VStack(spacing:14) { HStack { measureCard("Вес","kg");measureCard("Рост","см") }; section("Тренировки");ForEach(store.trainingWorkouts){w in NavigationLink { WorkoutView(workout:w) } label:{Card{HStack{VStack(alignment:.leading,spacing:6){Text(w.title).font(.headline);Text("\(w.exercises.count) упражнений").font(.subheadline).foregroundStyle(.secondary)};Spacer();Image(systemName:store.hasRealActiveWorkout(for:w.id) ? "arrow.clockwise.circle.fill":"arrow.right.circle.fill").font(.title2).foregroundStyle(.indigo)}}.contentShape(Rectangle())}.buttonStyle(.plain)};section("Вода сегодня");Card{VStack(alignment:.leading,spacing:12){HStack{Text("\(store.todayML) мл").font(.title2.bold());Spacer();Text("Осталось \(3000-store.todayML) мл").foregroundStyle(.secondary)};LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:5),spacing:12){ForEach(0..<15,id:\.self){i in Button{store.addWater()} label:{Circle().fill(i<store.todayML/200 ? .cyan : Color.secondary.opacity(0.15)).frame(width:32,height:32).overlay(Circle().stroke(.cyan.opacity(0.35),lineWidth:1))}.buttonStyle(.plain).disabled(store.todayML>=3000).accessibilityLabel("Порция \(i+1), 200 миллилитров")}};Text("Цель 3000 мл · порция 200 мл").font(.caption).foregroundStyle(.secondary)}} }.padding() }.background(Color(uiColor:.secondarySystemGroupedBackground)).navigationTitle("focus").toolbar{ToolbarItem(placement:.topBarTrailing){Button{kind="weight";value="";showMeasure=true} label: {Image(systemName:"plus")}}}.sheet(isPresented:$showMeasure){NavigationStack{Form{Picker("Показатель",selection:$kind){Text("Вес").tag("weight");Text("Рост").tag("height")};TextField(kind=="weight" ? "Вес, кг":"Рост, см",text:$value).keyboardType(.decimalPad)}.navigationTitle("Новое измерение").toolbar{ToolbarItem(placement:.confirmationAction){Button("Сохранить"){if let x=Double(value.replacingOccurrences(of:",",with:".")),x>0{store.measures.append(.init(kind:kind,value:x));store.save()};showMeasure=false}};ToolbarItem(placement:.cancellationAction){Button("Отмена"){showMeasure=false}}}}} } }
 @ViewBuilder func measureCard(_ title:String,_ unit:String)->some View {let k=title=="Вес" ? "weight":"height";let latest=store.measures.filter{$0.kind==k}.max{$0.date<$1.date};Card{VStack(alignment:.leading){Text(title).foregroundStyle(.secondary);Text(latest.map{"\($0.value.formatted(.number.precision(.fractionLength(0...1)))) \(unit)"} ?? "Добавить").font(.title3.bold());Button("Изменить"){kind=k;value="";showMeasure=true}.font(.caption)}} }
 func section(_ name:String)->some View{HStack{Text(name).font(.title3.bold());Spacer()}.padding(.top,6)} }
struct WorkoutView: View {
    @Environment(Store.self) var store
    let workout: Training
    @State private var resumed = false

    var body: some View {
        let session = store.current(workout)
        List {
            ForEach(Array(session.exercises.enumerated()), id: \.element.id) { index, log in
                NavigationLink { ExerciseView(workout: workout, index: index) } label: {
                    let exercise = store.exercise(log.actualID, workoutID: workout.id)
                    HStack {
                        Image(uiImage: exerciseUIImage(exercise.image, imageData: exercise.imageData))
                            .resizable().scaledToFit().frame(width: 52, height: 52)
                            .clipShape(RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading) {
                            Text(exercise.title)
                            Text(log.status == "skipped" ? "Пропущено" : "Упражнение \(index + 1)")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if log.status == "completed" { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                    }
                }
            }
            if !session.exercises.isEmpty {
                Button("Завершить тренировку") { store.finish() }.buttonStyle(.borderedProminent)
            }
        }
        .navigationTitle(workout.title)
        .navigationDestination(isPresented: $resumed) {
            if !workout.exercises.isEmpty {
                ExerciseView(workout: workout, index: min(store.session?.current ?? 0, workout.exercises.count - 1))
            }
        }
        .onAppear {
            if store.session?.workoutID == workout.id && !resumed && !session.exercises.isEmpty { resumed = true }
        }
        .onChange(of: session.current) { _, newValue in
            if newValue > 0 && newValue < workout.exercises.count { resumed = true }
        }
        .animation(.snappy, value: session.current)
    }
}
struct ExerciseView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workout: Training
    let index: Int
    @State private var showReplacement = false
    @State private var showNext = false
    var body: some View {
        let session = store.current(workout)
        let entry = session.exercises[index]
        let exercise = store.exercise(entry.actualID, workoutID: workout.id)
        ScrollView { VStack(spacing: 16) {
            exerciseImage(exercise)
            setsCard(entry)
            instructionCard(entry)
            historyCard(entry)
            navigationButtons(session)
        }.padding() }
        .navigationTitle(exercise.title)
        .navigationDestination(isPresented: $showNext) { ExerciseView(workout: workout,index: min(index + 1,session.exercises.count - 1)) }
        .simultaneousGesture(DragGesture(minimumDistance:55).onEnded { value in if value.translation.width < -60 { skipCurrent() } })
        .confirmationDialog("Выберите замену",isPresented:$showReplacement,titleVisibility:.visible) {
            ForEach(Catalog.all.filter { $0.id != entry.exerciseID }) { replacement in
                Button(replacement.title) { store.mutate { $0.exercises[index].actualID = replacement.id } }
            }
        }
    }
    private func exerciseImage(_ exercise:Exercise)->some View {
        Image(uiImage:exerciseUIImage(exercise.image, imageData: exercise.imageData)).resizable().scaledToFit().frame(maxHeight:240).frame(maxWidth:.infinity).background(.background,in:RoundedRectangle(cornerRadius:20))
    }
    private func setsCard(_ entry:ExerciseLog)->some View {
        Card { VStack(alignment:.leading,spacing:12) {
            Text("Подходы").font(.headline)
            ForEach(entry.sets.indices,id:\.self) { row in setRow(entry.sets[row],row:row) }
            HStack { Button("+ Подход") { store.mutate { $0.exercises[index].sets.append(SetLog()) } }; if entry.sets.count > 2 { Button("− последний") { store.mutate { $0.exercises[index].sets.removeLast() } } } }
        } }
    }
    private func setRow(_ set:SetLog,row:Int)->some View {
        HStack {
            Text("\(row+1)").frame(width:24)
            TextField("кг",text:Binding(get:{set.weight},set:{value in store.mutate { state in state.exercises[index].sets[row].weight=value; if row==0 && state.exercises[index].sets.count>1 && state.exercises[index].sets[1].weight.isEmpty { state.exercises[index].sets[1].weight=value } }})).keyboardType(.decimalPad).textFieldStyle(.roundedBorder)
            TextField("повторы",text:Binding(get:{set.reps},set:{value in store.mutate { $0.exercises[index].sets[row].reps=value }})).keyboardType(.numberPad).textFieldStyle(.roundedBorder)
            Button { store.mutate { $0.exercises[index].sets[row].skipped.toggle() } } label: { Image(systemName:set.skipped ? "xmark.circle.fill":"checkmark.circle") }.tint(set.skipped ? .red:.green)
        }
    }
    private func instructionCard(_ entry:ExerciseLog)->some View {
        Card { VStack(alignment:.leading) { Text("Техника").font(.headline); TextEditor(text:Binding(get:{store.exerciseInstruction(for:entry,workoutID:workout.id) ?? store.exercise(entry.actualID,workoutID:workout.id).technique},set:{value in store.setExerciseInstruction(value,for:entry,workoutID:workout.id)})).frame(minHeight:100) } }
    }
    private func historyCard(_ entry:ExerciseLog)->some View {
        let recentRecords = store.records
            .filter { record in record.exercises.contains { $0.exerciseID == entry.exerciseID } }
            .prefix(3)
            .map { "\($0.name) · \($0.date.ruShort)" }
        return Card {
            VStack(alignment: .leading) {
                Text("Последние выполнения").font(.headline)
                Text(recentRecords.joined(separator: "\n"))
            }
        }
    }
    private func navigationButtons(_ session:Session)->some View {
        VStack(spacing:10) {
            Button("Заменить упражнение") { showReplacement=true }.buttonStyle(.bordered)
            Button(index+1<session.exercises.count ? "Далее":"К списку") { store.mutate { $0.exercises[index].status="completed";$0.current=min(index+1,$0.exercises.count-1) }; if index+1<session.exercises.count { showNext=true } else { dismiss() } }.buttonStyle(.borderedProminent)
            Button("Пропустить") { skipCurrent() }.font(.caption)
        }
    }
    private func skipCurrent() { store.mutate { $0.exercises[index].status="skipped";$0.current=min(index+1,$0.exercises.count-1) }; dismiss() }
}
struct ProgressView:View { @Environment(Store.self) var store; var body:some View {NavigationStack{List{Section("Итоги"){LabeledContent("Завершено тренировок",value:"\(store.records.count)");LabeledContent("Тоннаж",value:"\(store.totalTonnage.formatted(.number.precision(.fractionLength(0...1)))) кг·повт.");LabeledContent("Подходов",value:"\(store.completedSets)")};ForEach(Catalog.workouts){w in Section(w.title){let rec=store.records.filter{$0.workoutID==w.id};if rec.isEmpty{Text("Пока нет выполнений").foregroundStyle(.secondary)};ForEach(rec){r in VStack(alignment:.leading,spacing:8){HStack{Text(r.date.ruLong).font(.headline);Spacer();Text("\(tonnage(r).formatted(.number.precision(.fractionLength(0...1)))) кг·повт.").foregroundStyle(.secondary)};ForEach(r.exercises){e in VStack(alignment:.leading){Text(Catalog.e(e.actualID).title).font(.subheadline);Text(e.sets.map{"\($0.weight) кг × \($0.reps)"}.joined(separator:" · ")).font(.caption).foregroundStyle(.secondary)}}}}}}}.navigationTitle("Прогресс")}}
 func tonnage(_ r:Record)->Double{Metrics.tonnage(r.exercises)} }
struct StatsView:View { @Environment(Store.self) var store; @State private var selectedWorkout="w1"; var body:some View {NavigationStack{ScrollView{VStack(spacing:14){Card{VStack(alignment:.leading,spacing:12){Text("Частота").font(.headline);LabeledContent("За неделю",value:"\(count(.weekOfYear))");LabeledContent("За месяц",value:"\(count(.month))");LabeledContent("Последняя тренировка",value:store.records.first?.date.ruShort ?? "—")}};Card{VStack(alignment:.leading,spacing:8){Text("Самый продуктивный день").font(.headline);let best=Dictionary(grouping:store.records){Calendar.current.startOfDay(for:$0.date)}.mapValues{rs in rs.reduce(0.0){$0+Metrics.tonnage($1.exercises)}}.max{$0.value<$1.value};Text(best.map{"\($0.key.ruLong) · \($0.value.formatted()) кг·повт."} ?? "Пока нет данных")};};Card{VStack(alignment:.leading){Text("Тренировки одного типа").font(.headline);Picker("Тренировка",selection:$selectedWorkout){ForEach(Catalog.workouts){w in Text(w.title).tag(w.id)}}.pickerStyle(.segmented);let recent=store.records.filter{$0.workoutID==selectedWorkout}.prefix(6);Chart { ForEach(Catalog.workouts.first(where:{$0.id==selectedWorkout})?.exercises ?? []) { ex in ForEach(Array(recent)){r in if let saved=r.exercises.first(where:{$0.exerciseID==ex.id}) { LineMark(x:.value("Дата",r.date),y:.value("Тоннаж",Metrics.tonnage([saved])),series:.value("Упражнение",ex.title)).foregroundStyle(by:.value("Упражнение",ex.title));PointMark(x:.value("Дата",r.date),y:.value("Тоннаж",Metrics.tonnage([saved]))).foregroundStyle(by:.value("Упражнение",ex.title)) } } } }.frame(height:220);Text("Тоннаж показан отдельно для каждого упражнения").font(.caption).foregroundStyle(.secondary)}};Card{VStack(alignment:.leading){Text("Вода · 7 дней").font(.headline);Chart { ForEach(lastWaterWeek(),id:\.day){d in BarMark(x:.value("День",d.day),y:.value("Мл",d.ml)).foregroundStyle(.cyan)} }.frame(height:170);ForEach(lastWaterWeek(),id:\.day){d in HStack{Text(d.day);Spacer();Text("\(d.ml) мл")}}}};Card{VStack(alignment:.leading){Text("Динамика измерений · 12 месяцев").font(.headline);ForEach(["weight","height"],id:\.self){k in let vals=store.measures.filter{$0.kind==k && $0.date>=Calendar.current.date(byAdding:.month,value:-12,to:Date())!}.sorted{$0.date<$1.date};if !vals.isEmpty{Text(k=="weight" ? "Вес, кг":"Рост, см").font(.subheadline);Chart(vals){m in LineMark(x:.value("Дата",m.date),y:.value("Значение",m.value)).foregroundStyle(.indigo)}.frame(height:150)}}}}}.padding()}.background(Color(uiColor:.secondarySystemGroupedBackground)).navigationTitle("Статистика")}}; func count(_ component:Calendar.Component)->Int{let now=Date();let start=Calendar.current.dateInterval(of:component,for:now)?.start ?? now;return store.records.filter{$0.date>=start}.count}; func lastWaterWeek()->[WaterDay]{(0..<7).compactMap{offset in guard let day=Calendar.current.date(byAdding:.day,value:offset-6,to:Date()) else{return nil};let f=DateFormatter();f.dateFormat="yyyy-MM-dd";f.timeZone = .current;let key=f.string(from:day);return store.water.first(where:{$0.day==key}) ?? WaterDay(day:key,ml:0)}} }
struct SettingsView:View { @Environment(Store.self) var store; @State private var importing=false; @State private var shareURL:URL?; @State private var confirmClear=false; @State private var message:String?; var body:some View {NavigationStack{List{Section("Данные"){Button{shareURL=store.export()} label: {Label("Экспорт JSON",systemImage:"square.and.arrow.up")};Button{importing=true} label: {Label("Импорт копии",systemImage:"square.and.arrow.down")};Button(role:.destructive){confirmClear=true} label: {Label("Очистить все данные",systemImage:"trash")}};Section("Напоминания"){Toggle("Вода · 09:00–23:00",isOn:Binding(get:{store.reminders},set:{store.reminders=$0;store.save();Task{await store.schedule()}}))};Section("Разработчик"){Link("Открыть Telegram",destination:URL(string:"https://t.me/sellyou4ss")!)};Section{Text("Данные хранятся только на этом устройстве.").foregroundStyle(.secondary)}}.navigationTitle("Настройки").fileImporter(isPresented:$importing,allowedContentTypes:[.json]){result in do{let url=try result.get();let accessed=url.startAccessingSecurityScopedResource();defer{if accessed{url.stopAccessingSecurityScopedResource()}};try store.restore(Data(contentsOf:url));message="Копия импортирована";Task{await store.schedule()}}catch{message="Не удалось импортировать: \(error.localizedDescription)"}}.confirmationDialog("Удалить все пользовательские данные?",isPresented:$confirmClear,titleVisibility:.visible){Button("Удалить данные",role:.destructive){store.clear()};Button("Отмена",role:.cancel){}} message:{Text("История тренировок, измерения, вода, инструкции и активная тренировка будут удалены.")}.sheet(item:Binding(get:{shareURL.map{ShareItem(url:$0)}},set:{shareURL=$0?.url})){item in ActivityView(url:item.url)}.alert("Информация",isPresented:Binding(get:{message != nil},set:{if !$0{message=nil}})){Button("OK"){message=nil}}message:{Text(message ?? "")}}}}
struct ShareItem:Identifiable{let id=UUID();let url:URL}
struct ActivityView:UIViewControllerRepresentable{let url:URL;func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:[url],applicationActivities:nil)};func updateUIViewController(_ controller:UIActivityViewController,context:Context){}}


func exerciseUIImage(_ name:String, imageData:Data? = nil)->UIImage {
 if let imageData, let customImage = UIImage(data: imageData) { return customImage }
 if let path=Bundle.main.path(forResource:name,ofType:"png"), let image=UIImage(contentsOfFile:path) { return image }
 return UIImage(systemName:"figure.strengthtraining.traditional") ?? UIImage()
}


