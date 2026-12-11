import XCTest
@testable import GymForTeenage

@MainActor final class StoreIntegrationTests:XCTestCase {
 private func tempURL()->URL { FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString+".json") }
 func testTuesdayThursdaySaturdayPlansStayIsolatedAcrossBackupRestore() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)}
  let store=Store(fileURL:url)
  let original=Dictionary(uniqueKeysWithValues:store.trainingWorkouts.map{($0.id,$0.exercises.map(\.id))})
  XCTAssertEqual(Set(store.trainingWorkouts.map(\.id)),Set(["w1","w2","w3"]))
  XCTAssertEqual(Set(store.trainingWorkouts.map(\.id)).count,3)
  XCTAssertNotEqual(original["w1"],original["w2"])
  XCTAssertNotEqual(original["w2"],original["w3"])

  var tuesday=store.editableWorkouts[0]
  tuesday.exercises[0]=CustomExercise(sourceID:"hammer",name:"Молотки вторника",muscleGroup:"руки",technique:"Техника вторника",imageData:Data([0,1,2,3]))
  var thursday=store.editableWorkouts[1]
  thursday.exercises.insert(CustomExercise(sourceID:"incline",name:"Жим под наклоном",muscleGroup:"грудь"),at:0)
  var saturday=store.editableWorkouts[2]
  saturday.exercises.swapAt(0,1)
  let customWorkout=CustomWorkout(name:"Моя тренировка",exercises:[CustomExercise(name:"Новое упражнение",muscleGroup:"спина")])
  store.saveWorkout(tuesday);store.saveWorkout(thursday);store.saveWorkout(saturday);store.saveWorkout(customWorkout)

  XCTAssertEqual(Set(store.workoutOverrides.keys),Set(["w1","w2","w3"]))
  XCTAssertEqual(store.trainingWorkout(id:"w1")?.exercises.first?.id,"hammer")
  XCTAssertEqual(store.trainingWorkout(id:"w2")?.exercises.first?.id,"incline")
  XCTAssertEqual(store.trainingWorkout(id:"w3")?.exercises.first?.id,original["w3"]?[1])
  XCTAssertEqual(store.trainingWorkout(id:"custom-workout-\(customWorkout.id.uuidString)")?.title,"Моя тренировка")
  XCTAssertEqual(store.trainingWorkout(id:"w1")?.exercises.first?.title,"Молотки вторника")
  XCTAssertEqual(store.trainingWorkout(id:"w1")?.exercises.first?.technique,"Техника вторника")
  XCTAssertEqual(store.exercise("hammer",workoutID:"w1").title,"Молотки вторника")
  XCTAssertEqual(store.exercise("hammer",workoutID:"w2").title,"Молотки")

  let backupURL=try XCTUnwrap(store.export());defer{try? FileManager.default.removeItem(at:backupURL)}
  let restoredURL=tempURL();defer{try? FileManager.default.removeItem(at:restoredURL)}
  let restored=Store(fileURL:restoredURL)
  try restored.restore(Data(contentsOf:backupURL))
  XCTAssertEqual(restored.trainingWorkout(id:"w1")?.exercises.first?.id,"hammer")
  XCTAssertEqual(restored.exercise("hammer",workoutID:"w1").title,"Молотки вторника")
  XCTAssertEqual(restored.exercise("hammer",workoutID:"w1").technique,"Техника вторника")
  XCTAssertEqual(restored.exercise("hammer",workoutID:"w2").title,"Молотки")
  XCTAssertEqual(restored.trainingWorkout(id:"w2")?.exercises.first?.id,"incline")
  XCTAssertEqual(restored.trainingWorkout(id:"w3")?.exercises.first?.id,original["w3"]?[1])
  XCTAssertEqual(restored.trainingWorkout(id:"custom-workout-\(customWorkout.id.uuidString)")?.exercises.first?.title,"Новое упражнение")
  XCTAssertEqual(restored.editableWorkouts.first?.exercises.first?.imageData,Data([0,1,2,3]))
 }

 func testActiveSessionsRemainAttachedToTheirWorkoutAndRestoreIndependently() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)}
  let store=Store(fileURL:url)
  let tuesday=try XCTUnwrap(store.trainingWorkout(id:"w1"))
  let thursday=try XCTUnwrap(store.trainingWorkout(id:"w2"))
  _=store.current(tuesday)
  store.mutate{$0.exercises[0].sets[0].weight="31";$0.exercises[0].sets[0].reps="8"}
  let tuesdayTriceps=try XCTUnwrap(store.session?.exercises.first(where:{$0.exerciseID=="triceps"}))
  store.setExerciseInstruction("Заметка вторника",for:tuesdayTriceps,workoutID:"w1")
  _=store.current(thursday)
  store.mutate{$0.exercises[0].sets[0].weight="47";$0.exercises[0].sets[0].reps="6"}
  let thursdayTriceps=try XCTUnwrap(store.session?.exercises.first(where:{$0.exerciseID=="triceps"}))
  XCTAssertNil(store.exerciseInstruction(for:thursdayTriceps,workoutID:"w2"))
  store.setExerciseInstruction("Заметка четверга",for:thursdayTriceps,workoutID:"w2")
  _=store.current(tuesday)
  XCTAssertEqual(store.session?.workoutID,"w1")
  XCTAssertEqual(store.session?.exercises[0].sets[0].weight,"31")
  XCTAssertEqual(store.session?.exercises[0].slotID,tuesday.exercises[0].slotID)
  _=store.current(thursday)
  XCTAssertEqual(store.session?.workoutID,"w2")
  XCTAssertEqual(store.session?.exercises[0].sets[0].weight,"47")
  XCTAssertEqual(store.session?.exercises[0].slotID,thursday.exercises[0].slotID)

  let reopened=Store(fileURL:url)
  XCTAssertEqual(Set(reopened.activeSessions.keys),Set(["w1","w2"]))
  _=reopened.current(try XCTUnwrap(reopened.trainingWorkout(id:"w1")))
  XCTAssertEqual(reopened.session?.exercises[0].sets[0].weight,"31")
  let restoredTuesdayTriceps=try XCTUnwrap(reopened.session?.exercises.first(where:{$0.exerciseID=="triceps"}))
  XCTAssertEqual(reopened.exerciseInstruction(for:restoredTuesdayTriceps,workoutID:"w1"),"Заметка вторника")
  _=reopened.current(try XCTUnwrap(reopened.trainingWorkout(id:"w2")))
  XCTAssertEqual(reopened.session?.exercises[0].sets[0].weight,"47")
  let restoredThursdayTriceps=try XCTUnwrap(reopened.session?.exercises.first(where:{$0.exerciseID=="triceps"}))
  XCTAssertEqual(reopened.exerciseInstruction(for:restoredThursdayTriceps,workoutID:"w2"),"Заметка четверга")

  let backupURL=try XCTUnwrap(store.export());defer{try? FileManager.default.removeItem(at:backupURL)}
  let importedURL=tempURL();defer{try? FileManager.default.removeItem(at:importedURL)}
  let imported=Store(fileURL:importedURL)
  try imported.restore(Data(contentsOf:backupURL))
  XCTAssertEqual(Set(imported.activeSessions.keys),Set(["w1","w2"]))
  _=imported.current(try XCTUnwrap(imported.trainingWorkout(id:"w1")))
  XCTAssertEqual(imported.session?.exercises[0].sets[0].weight,"31")
  _=imported.current(try XCTUnwrap(imported.trainingWorkout(id:"w2")))
  XCTAssertEqual(imported.session?.exercises[0].sets[0].weight,"47")
 }

 func testReorderedWorkoutKeepsExerciseProgressWithItsStableSlot() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)}
  let store=Store(fileURL:url)
  let workout=try XCTUnwrap(store.trainingWorkout(id:"w1"))
  _=store.current(workout)
  store.mutate{$0.exercises[1].sets[0].weight="52";$0.exercises[1].sets[0].reps="7"}
  var edited=try XCTUnwrap(store.editableWorkouts.first)
  edited.exercises.swapAt(0,1)
  store.saveWorkout(edited)
  let updated=try XCTUnwrap(store.trainingWorkout(id:"w1"))
  let session=store.current(workout)
  XCTAssertEqual(updated.exercises[0].id,"tbar")
  XCTAssertEqual(session.exercises[0].exerciseID,"tbar")
  XCTAssertEqual(session.exercises[0].sets[0].weight,"52")
  XCTAssertEqual(session.current,1)
 }
 func testEmptyEditedWorkoutCanPersistAndRestoreSafely() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)}
  let store=Store(fileURL:url)
  _=store.current(try XCTUnwrap(store.trainingWorkout(id:"w3")))
  var plan=try XCTUnwrap(store.editableWorkouts.first(where:{$0.sourceID=="w3"}))
  plan.exercises=[]
  store.saveWorkout(plan)
  let emptySession=store.current(try XCTUnwrap(store.trainingWorkout(id:"w3")))
  XCTAssertTrue(emptySession.exercises.isEmpty)
  XCTAssertEqual(emptySession.current,0)
  let reopened=Store(fileURL:url)
  XCTAssertNil(reopened.error)
  XCTAssertTrue(reopened.trainingWorkout(id:"w3")?.exercises.isEmpty == true)
 }
 func testActiveWorkoutPersistsAndRestoresAllFields() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)}
  let first=Store(fileURL:url);let workout=Catalog.workouts[0];first.current(workout)
  first.mutate{$0.current=2;$0.exercises[0].sets[0].weight="42.5";$0.exercises[0].sets[0].reps="9";$0.exercises[1].status="skipped"}
  let reopened=Store(fileURL:url);XCTAssertEqual(reopened.session?.current,2);XCTAssertEqual(reopened.session?.exercises[0].sets[0].weight,"42.5");XCTAssertEqual(reopened.session?.exercises[0].sets[0].reps,"9");XCTAssertEqual(reopened.session?.exercises[1].status,"skipped")
 }
 func testSavedWorkoutOverrideRefreshesHomeWorkoutAndActiveSessionAcrossRestart() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)}
  let store=Store(fileURL:url)
  let staleWorkout=store.trainingWorkouts[0]
  _=store.current(staleWorkout)
  store.mutate { $0.exercises[0].sets[0].weight="42" }

  var plan=store.editableWorkouts[0]
  plan.exercises[0]=CustomExercise(sourceID:"hammer",name:"Молотки",muscleGroup:"руки")
  store.saveWorkout(plan)

  let refreshed=store.trainingWorkouts[0]
  XCTAssertEqual(refreshed.exercises[0].id,"hammer")
  let active=store.current(staleWorkout)
  XCTAssertEqual(active.exercises[0].exerciseID,"hammer")
  XCTAssertEqual(active.exercises[0].actualID,"hammer")
  XCTAssertEqual(active.exercises[0].sets[0].weight,"42")

  let reopened=Store(fileURL:url)
  XCTAssertEqual(reopened.trainingWorkouts[0].exercises[0].id,"hammer")
  let resumed=reopened.current(staleWorkout)
  XCTAssertEqual(resumed.exercises[0].actualID,"hammer")
  XCTAssertEqual(resumed.exercises[0].sets[0].weight,"42")
 }
 func testMeasurementsAndWaterRoundTrip() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url)
  s.measures=[Measure(kind:"weight",value:61),Measure(kind:"height",value:171)];s.water=[WaterDay(day:s.today,ml:800)];s.save()
  let restored=Store(fileURL:url);XCTAssertEqual(restored.measures.count,2);XCTAssertEqual(restored.water.first(where:{$0.day==restored.today})?.ml,800)
 }
 func testImportRejectsMalformedAndLeavesExistingStateUntouched() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);s.measures=[Measure(kind:"weight",value:70)];s.save();let before=try Data(contentsOf:url)
  XCTAssertThrowsError(try s.restore(Data("{bad".utf8)));XCTAssertEqual(s.measures.first?.value,70);XCTAssertEqual(try Data(contentsOf:url),before)
 }
 func testImportAtomicallyReplacesData() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);s.measures=[Measure(kind:"height",value:160)];s.save()
  let incoming=Backup(records:[],measures:[Measure(kind:"weight",value:50)],water:[],session:nil,instructions:[:],reminders:false);let data=try JSONEncoder.pretty.encode(incoming);try s.restore(data);XCTAssertEqual(s.measures.count,1);XCTAssertEqual(s.measures.first?.kind,"weight");let reopened=Store(fileURL:url);XCTAssertEqual(reopened.measures.first?.value,50)
 }
 func testWaterHistoryRetentionAndClear() {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);let old=Calendar.current.date(byAdding:.day,value:-9,to:Date())!;let f=DateFormatter();f.dateFormat="yyyy-MM-dd";s.water=[WaterDay(day:f.string(from:old),ml:100),WaterDay(day:s.today,ml:400)];s.rollWater();XCTAssertNil(s.water.first(where:{$0.day==f.string(from:old)}));XCTAssertEqual(s.water.first(where:{$0.day==s.today})?.ml,400);s.clear();XCTAssertTrue(s.records.isEmpty && s.measures.isEmpty && s.session==nil)
 }

 func testCorruptLocalStoreIsNotOverwrittenOnLaunch() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let original=Data("not-json".utf8);try original.write(to:url)
  let opened=Store(fileURL:url);XCTAssertNotNil(opened.error);XCTAssertEqual(try Data(contentsOf:url),original)
 }
 func testExportProducesVersionedJSONAndClearPersists() throws {
  let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);s.measures=[Measure(kind:"weight",value:55),Measure(kind:"height",value:168)];s.save()
  let exported=try XCTUnwrap(s.export());let backup=try JSONDecoder.iso.decode(Backup.self,from:Data(contentsOf:exported));XCTAssertEqual(backup.version,1);XCTAssertEqual(backup.measures.count,2);try? FileManager.default.removeItem(at:exported)
  s.clear();let restored=Store(fileURL:url);XCTAssertTrue(restored.measures.isEmpty);XCTAssertTrue(restored.water.count<=7)
 }
func testUnsupportedVersionImportDoesNotReplaceCurrentData() throws {
   let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);s.measures=[Measure(kind:"weight",value:72)];s.save();let before=try Data(contentsOf:url)
   var b=Backup(records:[],measures:[],water:[],session:nil,instructions:[:],reminders:false);b.version=99;let data=try JSONEncoder.pretty.encode(b)
   XCTAssertThrowsError(try s.restore(data));XCTAssertEqual(s.measures.first?.value,72);XCTAssertEqual(try Data(contentsOf:url),before)
  }
  func testRecoverExerciseRestoresSkippedAndPreservesSets() throws {
   let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);let workout=Catalog.workouts[0];s.current(workout)
   s.mutate { state in state.exercises[0].status="skipped"; state.exercises[0].sets[0].weight="50"; state.exercises[0].sets[0].reps="5" }
   s.recoverExercise(at: 0)
   XCTAssertEqual(s.session?.exercises[0].status,"pending")
   XCTAssertEqual(s.session?.exercises[0].sets[0].weight,"50")
   XCTAssertEqual(s.session?.exercises[0].sets[0].reps,"5")
   XCTAssertEqual(s.session?.current,0)
  }
  func testRecoverExerciseDoesNotDuplicate() throws {
   let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);let workout=Catalog.workouts[0];s.current(workout)
   s.mutate { state in state.exercises[0].status="skipped" }
   s.recoverExercise(at: 0)
   s.recoverExercise(at: 0)
   XCTAssertEqual(s.session?.exercises.count,workout.exercises.count)
   XCTAssertEqual(s.session?.exercises[0].status,"pending")
  }
  func testCreatineTogglePersistsAndResetsOnNewDay() throws {
   let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url)
   s.creatineToggle()
   XCTAssertTrue(s.todayCreatine)
   let reopened=Store(fileURL:url)
   XCTAssertTrue(reopened.todayCreatine)
   let yesterday=Calendar.current.date(byAdding:.day,value:-1,to:Date())!
   let yesterdayKey=Store.dayKey(yesterday)
   reopened.creatineLog[yesterdayKey]=false
   reopened.creatineLog[reopened.today]=true
   reopened.save()
   let next=Store(fileURL:url)
   XCTAssertEqual(next.todayCreatine,true)
   XCTAssertEqual(next.creatineLog[yesterdayKey],false)
  }
  func testCreatineHistorySurvivesRestart() throws {
   let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url)
   let yesterday=Calendar.current.date(byAdding:.day,value:-1,to:Date())!
   let yk=Store.dayKey(yesterday)
   s.creatineLog[yk]=true
   s.creatineLog[s.today]=false
   s.save()
   let reopened=Store(fileURL:url)
   XCTAssertEqual(reopened.creatineLog[yk],true)
   XCTAssertEqual(reopened.creatineLog[s.today],false)
  }
  func testSkippedExerciseStatusPersists() throws {
   let url=tempURL();defer{try? FileManager.default.removeItem(at:url)};let s=Store(fileURL:url);let workout=Catalog.workouts[0];s.current(workout)
   s.mutate { state in state.exercises[0].status="skipped"; state.exercises[0].sets[0].weight="30" }
   let reopened=Store(fileURL:url)
   XCTAssertEqual(reopened.session?.exercises[0].status,"skipped")
   XCTAssertEqual(reopened.session?.exercises[0].sets[0].weight,"30")
  }
}



