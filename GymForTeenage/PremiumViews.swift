import SwiftUI
import PhotosUI
import Charts
import UniformTypeIdentifiers
import UIKit
import Foundation

struct PremiumRootView: View {
    @Environment(Store.self) private var store
    @AppStorage(TeenTheme.monochromeKey) private var isMonochrome = false
    @State private var selection = 0
    @State private var aiInsightsCoordinator = AIInsightsCoordinator()
    @State private var aiConsentStore = AIConsentStore()
    @State private var taskStore = TaskStore()
    @State private var taskNotificationManager = TaskNotificationManager.shared
    var body: some View {
        ZStack(alignment: .bottom) {
            TeenTheme.ink.ignoresSafeArea()
            Group {
                switch selection {
                case 0: PremiumHomeView()
                case 1: PremiumProgressView()
                case 2: PremiumStatisticsView()
                default: PremiumSettingsView()
                }
            }
            .id(isMonochrome) // пересборка дерева при смене темы
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
            PremiumTabBar(selection: $selection).padding(.horizontal, 20).padding(.bottom, 8)
        }
        .environment(aiInsightsCoordinator)
        .environment(aiConsentStore)
        .environment(taskStore)
        .environment(taskNotificationManager)
        .tint(TeenTheme.lime)
        .preferredColorScheme(.dark)
        .alert("Сообщение", isPresented: Binding(get: { store.error != nil }, set: { if !$0 { store.error = nil } })) {
            Button("ОК") { store.error = nil }
        } message: { Text(store.error ?? "") }
    }
}

private struct PremiumTabBar: View {
    @Binding var selection: Int
    private let items = [("Главная", "house.fill"), ("Прогресс", "chart.line.uptrend.xyaxis"), ("Статистика", "chart.bar.fill"), ("Настройки", "slider.horizontal.3")]
    var body: some View {
        HStack(spacing: 4) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                Button { selection = index } label: {
                    VStack(spacing: 4) {
                        Image(systemName: item.1).font(.subheadline.weight(.semibold))
                        Text(item.0).font(.caption2.weight(.semibold))
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 9)
                    .foregroundStyle(selection == index ? TeenTheme.ink : TeenTheme.muted)
                    .background(selection == index ? TeenTheme.lime : .clear, in: Capsule())
                }.buttonStyle(TeenPressStyle())
            }
        }
        .padding(6)
        .modifier(TabBarGlassBackground())
        .overlay(Capsule().stroke(TeenTheme.line, lineWidth: 1))
        .overlay(
            Capsule().stroke(
                LinearGradient(colors: [.white.opacity(0.35), .clear, .white.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing),
                lineWidth: 0.8
            )
        )
    }
}

/// Стеклянный фон таббара: Liquid Glass на iOS 26+ (сборка с Xcode 26 / Swift 6.2),
/// иначе полупрозрачный материал с размытием.
private struct TabBarGlassBackground: ViewModifier {
    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
        #else
        content.background(.ultraThinMaterial, in: Capsule())
        #endif
    }
}

/// Видимость карточек на «Главной». Только отображение: данные, статистика и расчёты не затрагиваются.
enum HomeCardVisibility {
    static let weightKey = "homeShowWeight"
    static let heightKey = "homeShowHeight"
    static let waterKey = "homeShowWater"
    static let creatineKey = "homeShowCreatine"
    static let oneTimeTasksKey = "homeShowOneTimeTasks"
    static let recurringTasksKey = "homeShowRecurringTasks"
}

struct PremiumHomeView: View {
    @Environment(Store.self) private var store
    @Environment(TaskStore.self) private var taskStore
    @Environment(TaskNotificationManager.self) private var notificationManager
    @AppStorage(HomeCardVisibility.weightKey) private var showWeight = true
    @AppStorage(HomeCardVisibility.heightKey) private var showHeight = true
    @AppStorage(HomeCardVisibility.waterKey) private var showWater = true
    @AppStorage(HomeCardVisibility.creatineKey) private var showCreatine = true
    @AppStorage(HomeCardVisibility.oneTimeTasksKey) private var showOneTimeTasksCard = true
    @AppStorage(HomeCardVisibility.recurringTasksKey) private var showRecurringTasksCard = true
    @State private var showMeasure = false
    @State private var kind = "weight"
    @State private var value = ""
    @State private var selectedWorkoutIndex = 0
    @State private var showOneTimeTasks = false
    @State private var showRecurringTasks = false
    @GestureState private var dragOffset: CGFloat = 0
    private let swipeThreshold: CGFloat = 80
    private var waterProgress: Double { Double(store.todayML) / 3000 }
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(spacing: 18) {
                    header
                    if showWeight || showHeight {
                        HStack(spacing: 12) {
                            if showWeight { measureCard("Вес", unit: "кг", kind: "weight", icon: "scalemass.fill", tint: TeenTheme.lime) }
                            if showHeight { measureCard("Рост", unit: "см", kind: "height", icon: "ruler.fill", tint: TeenTheme.ice) }
                        }
                    }
                    workoutCarousel
                    if showWater { waterCard }
                    if showCreatine { creatineCard }
                    if showOneTimeTasksCard || showRecurringTasksCard { tasksSection }
                }
                .padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 112)
                .sheet(isPresented: $showOneTimeTasks) {
                    OneTimeTaskView()
                }
                .sheet(isPresented: $showRecurringTasks) {
                    RecurringTaskView()
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(isPresented: $showMeasure) {
                measureSheet
                    .presentationDetents([.height(280)])
                    .presentationDragIndicator(.visible)
                    .presentationBackground(TeenTheme.surface)
                    .presentationCornerRadius(28)
            }
            .sheet(isPresented: $showOneTimeTasks) {
                OneTimeTaskView()
                    .environment(taskStore)
                    .environment(notificationManager)
            }
            .sheet(isPresented: $showRecurringTasks) {
                RecurringTaskView()
                    .environment(taskStore)
                    .environment(notificationManager)
            }
        }
    }
    private var workoutCarousel: some View {
        let workouts = store.trainingWorkouts
        let selectedIndex = min(selectedWorkoutIndex, max(workouts.count - 1, 0))
        return VStack(spacing: 10) {
            HStack {
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    if selectedIndex > 0 { selectedWorkoutIndex = selectedIndex - 1 }
                } } label: {
                    Image(systemName: "arrow.left")
                        .font(.title3)
                        .foregroundStyle(selectedIndex == 0 ? TeenTheme.muted : TeenTheme.lime)
                        .frame(width: 30, height: 30)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("Предыдущая тренировка")
                Spacer()
                if !workouts.isEmpty {
                    workoutCard(workouts[selectedIndex], isSelected: true)
                        .offset(x: dragOffset)
                        .gesture(workoutSwipeGesture)
                }
                Spacer()
                Button { withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                    if selectedIndex < workouts.count - 1 { selectedWorkoutIndex = selectedIndex + 1 }
                } } label: {
                    Image(systemName: "arrow.right")
                        .font(.title3)
                        .foregroundStyle(selectedIndex == workouts.count - 1 ? TeenTheme.muted : TeenTheme.lime)
                        .frame(width: 30, height: 30)
                        .background(.ultraThinMaterial, in: Circle())
                }
                .buttonStyle(PlainButtonStyle())
                .accessibilityLabel("Следующая тренировка")
            }
            HStack(spacing: 6) {
                ForEach(workouts.indices, id: \.self) { i in
                    Capsule().fill(i == selectedIndex ? TeenTheme.lime : TeenTheme.line).frame(width: i == selectedIndex ? 22 : 8, height: 6)
                        .animation(.spring(response: 0.3, dampingFraction: 0.7), value: selectedWorkoutIndex)
                }
            }
        }
        .onChange(of: workouts.count) { _, count in selectedWorkoutIndex = min(selectedWorkoutIndex, max(count - 1, 0)) }
    }
    private var workoutSwipeGesture: some Gesture {
        let workoutCount = store.trainingWorkouts.count
        let selectedIndex = min(selectedWorkoutIndex, max(workoutCount - 1, 0))
        return DragGesture(minimumDistance: 20)
            .updating($dragOffset) { value, state, _ in
                if abs(value.translation.width) > abs(value.translation.height) && abs(value.translation.width) > 10 {
                    state = value.translation.width * 0.5
                }
            }
            .onEnded { value in
                let t = value.translation.width
                guard abs(t) > abs(value.translation.height) else { return }
                if t < 0 && selectedIndex < workoutCount - 1 {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedWorkoutIndex = selectedIndex + 1 }
                } else if t > 0 && selectedIndex > 0 {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) { selectedWorkoutIndex = selectedIndex - 1 }
                }
            }
    }
    private var header: some View {
        HStack(alignment: .bottom) {
            Text("focus").font(.system(size: 34, weight: .bold, design: .rounded))
            Spacer()
        }
    }
    private func latest(_ kind: String) -> Measure? { store.measures.filter { $0.kind == kind }.max { $0.date < $1.date } }
    private func measureCard(_ title: String, unit: String, kind: String, icon: String, tint: Color) -> some View {
        Button { self.kind = kind; value = ""; showMeasure = true } label: {
            TeenCard {
                HStack(spacing: 12) {
                    Image(systemName: icon).foregroundStyle(tint).font(.title3)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(latest(kind).map { "\($0.value.formatted(.number.precision(.fractionLength(0...1))))" } ?? "—").font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("\(title) · \(unit)").font(.caption2.weight(.medium)).foregroundStyle(TeenTheme.muted)
                    }
                    Spacer()
                }
                .frame(maxWidth: .infinity).frame(height: 72, alignment: .leading)
            }.frame(maxWidth: .infinity)
        }.buttonStyle(TeenPressStyle())
    }
    private func workoutCard(_ workout: Training, isSelected: Bool = false) -> some View {
        let active = store.hasRealActiveWorkout(for: workout.id)
        let dayOfWeek = ["w1": "Вторник", "w2": "Четверг", "w3": "Суббота"][workout.id] ?? workout.title
        let ordinal = (store.trainingWorkouts.firstIndex(where: { $0.id == workout.id }) ?? 0) + 1
        return NavigationLink { PremiumWorkoutView(workout: workout) } label: {
            TeenCard {
                HStack(spacing: 14) {
                    Text(dayOfWeek).font(.system(.caption, design: .rounded, weight: .bold)).foregroundStyle(active ? TeenTheme.lime : (isSelected ? TeenTheme.lime : .white)).padding(.horizontal, 12).frame(height: 42).background((active ? TeenTheme.lime : (isSelected ? TeenTheme.lime : .white)).opacity(0.13), in: Capsule())
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Тренировка \(ordinal)").font(.headline)
                    }
                }
                .frame(maxWidth: .infinity, minHeight: workoutCardMinHeight, alignment: .leading)
            }
        }.buttonStyle(TeenPressStyle())
    }
    /// Минимальная высота плашки тренировки: увеличивается только когда все дополнительные блоки на «Главной» отключены.
    private var workoutCardMinHeight: CGFloat {
        let anyExtraVisible = showWater || showCreatine || showOneTimeTasksCard || showRecurringTasksCard
        return anyExtraVisible ? 0 : 150
    }
    private var waterCard: some View {
        TeenCard {
            HStack(spacing: 12) {
                ZStack {
                    Circle().stroke(TeenTheme.raised, lineWidth: 10)
                    Circle().trim(from: 0, to: waterProgress).stroke(TeenTheme.ice, style: StrokeStyle(lineWidth: 10, lineCap: .round)).rotationEffect(.degrees(-90)).animation(.easeInOut(duration: 0.35), value: waterProgress)
                    VStack(spacing: 1) {
                        Text("\(store.todayML)").font(.system(.title3, design: .rounded, weight: .bold)).monospacedDigit()
                        Text("мл").font(.caption2).foregroundStyle(TeenTheme.muted)
                    }
                }.frame(width: 80, height: 80)
                Spacer()
                Button { store.addWater() } label: { Label("+ 200 мл", systemImage: "drop.fill").font(.subheadline.weight(.bold)).foregroundStyle(TeenTheme.ink).padding(.horizontal, 16).padding(.vertical, 10).background(TeenTheme.ice, in: Capsule()) }.disabled(store.todayML >= 3000).buttonStyle(TeenPressStyle())
            }
        }
    }
    private var creatineCard: some View {
        TeenCard {
            HStack(spacing: 14) {
                ZStack {
                    Circle().stroke(TeenTheme.ice, lineWidth: 2)
                    Image(systemName: store.todayCreatine ? "checkmark.circle.fill" : "drop.circle.fill")
                        .foregroundStyle(store.todayCreatine ? TeenTheme.ice : TeenTheme.muted)
                        .font(.title3)
                }
                .frame(width: 44, height: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Креатин").font(.subheadline.weight(.semibold))
                }
                Spacer()
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.7)) {
                        store.creatineToggle()
                    }
                } label: {
                    Image(systemName: store.todayCreatine ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(store.todayCreatine ? TeenTheme.ice : TeenTheme.muted)
                        .font(.title2)
                }
                .buttonStyle(TeenPressStyle())
            }
        }
    }
    
    private var tasksSection: some View {
        HStack(spacing: 12) {
            if showOneTimeTasksCard {
                Button {
                    showOneTimeTasks = true
                } label: {
                    taskCard(title: "Разовая", icon: "checklist")
                }
                .buttonStyle(TeenPressStyle())
            }
            
            if showRecurringTasksCard {
                Button {
                    showRecurringTasks = true
                } label: {
                    taskCard(title: "Регулярная", icon: "repeat")
                }
                .buttonStyle(TeenPressStyle())
            }
        }
    }
    
    private func taskCard(title: String, icon: String) -> some View {
        TeenCard {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(TeenTheme.lime)
                    .font(.title3)
                Text(title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 72)
        }
        .frame(maxWidth: .infinity)
    }
    
    private var measureSheet: some View {
        let isWeight = kind == "weight"
        let title = isWeight ? "Вес тела" : "Рост"
        let unit = isWeight ? "кг" : "см"
        let hint = isWeight ? "Введи текущий вес в килограммах" : "Введи текущий рост в сантиметрах"
        let icon = isWeight ? "scalemass.fill" : "ruler.fill"
        let tint = isWeight ? TeenTheme.lime : TeenTheme.ice
        return VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(tint).font(.title3)
                Text(title).font(.headline).foregroundStyle(.white)
                Spacer()
            }
            Text(hint).font(.caption).foregroundStyle(TeenTheme.muted)
            HStack(spacing: 10) {
                TextField("0", text: $value)
                    .keyboardType(.decimalPad)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(.white)
                Text(unit).font(.headline).foregroundStyle(TeenTheme.muted)
            }
            .padding(14)
            .background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            HStack(spacing: 10) {
                Button { showMeasure = false } label: {
                    Text("Отмена").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(TeenTheme.raised, in: Capsule())
                }
                .buttonStyle(TeenPressStyle())
                Button {
                    if let input = Double(value.replacingOccurrences(of: ",", with: ".")), input > 0 {
                        store.measures.append(.init(kind: kind, value: input))
                        store.save()
                    }
                    showMeasure = false
                } label: {
                    Text("Сохранить").font(.subheadline.weight(.bold)).foregroundStyle(TeenTheme.ink)
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(TeenTheme.lime, in: Capsule())
                }
                .buttonStyle(TeenPressStyle())
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(TeenTheme.surface)
    }
}

struct PremiumWorkoutView: View {
    @Environment(Store.self) private var store
    let workout: Training
    @State private var showRecovery = false
    var body: some View {
        let session = store.current(workout)
        ScrollView { VStack(spacing: 14) {
            TeenCard { HStack { VStack(alignment: .leading, spacing: 5) { Text(workout.title).font(.title2.bold()); Text("\(session.exercises.filter { $0.status == "completed" }.count) из \(session.exercises.count) упражнений").foregroundStyle(TeenTheme.muted).font(.caption) }; Spacer(); ZStack { Circle().stroke(TeenTheme.raised, lineWidth: 6); Circle().trim(from: 0, to: session.exercises.isEmpty ? 0 : Double(session.exercises.filter { $0.status == "completed" || $0.status == "skipped" }.count) / Double(session.exercises.count)).stroke(TeenTheme.ice, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)); Text("\(session.exercises.isEmpty ? 0 : session.current + 1)").font(.headline) }.frame(width: 50, height: 50) } }
            if session.exercises.contains(where: { $0.status == "skipped" }) {
                Button { showRecovery = true } label: {
                    HStack {
                        Image(systemName: "arrow.counterclockwise")
                        Text("Вернуть пропущенное")
                    }.font(.subheadline.weight(.semibold)).foregroundStyle(TeenTheme.lime)
                        .frame(maxWidth: .infinity).padding(.vertical, 10)
                        .background(TeenTheme.lime.opacity(0.12), in: Capsule())
                }.buttonStyle(TeenPressStyle())
            }
            ForEach(Array(session.exercises.enumerated()), id: \.element.id) { index, entry in NavigationLink { PremiumExerciseView(workout: workout, index: index) } label: { exerciseRow(entry, index: index) }.buttonStyle(TeenPressStyle()) }
            if !session.exercises.isEmpty {
                Button { store.finish() } label: { Text("Завершить тренировку").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15).foregroundStyle(TeenTheme.ink).background(TeenTheme.lime, in: Capsule()) }.buttonStyle(TeenPressStyle())
            }
        }.padding(20).padding(.bottom, 120) }.background(TeenTheme.ink).navigationBarTitleDisplayMode(.inline).toolbar { ToolbarItem(placement: .principal) { Text(workout.title.uppercased()).font(.caption.weight(.bold)) } }
        .confirmationDialog("Восстановить пропущенное упражнение?", isPresented: $showRecovery, titleVisibility: .visible) {
            ForEach(Array(session.exercises.enumerated()), id: \.element.id) { idx, entry in
                if entry.status == "skipped" {
                    Button("Вернуть \"\(store.exercise(entry.actualID, workoutID: workout.id).title)\"") {
                        store.recoverExercise(at: idx)
                    }
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: { Text("Упражнение вернётся на своё место в тренировке, все значения сохранятся.") }
    }
    private func exerciseRow(_ entry: ExerciseLog, index: Int) -> some View { let exercise = store.exercise(entry.actualID, workoutID: workout.id); return TeenCard { HStack(spacing: 13) { Image(uiImage: exerciseUIImage(exercise.image, imageData: exercise.imageData)).resizable().scaledToFill().frame(width: 54, height: 54).clipShape(Circle()); VStack(alignment: .leading, spacing: 4) { Text(exercise.title).font(.subheadline.weight(.semibold)); Text(entry.status == "skipped" ? "Пропущено" : "Упражнение \(index + 1)").font(.caption).foregroundStyle(entry.status == "skipped" ? .red : TeenTheme.muted) }; Spacer(); Image(systemName: entry.status == "completed" ? "checkmark.circle.fill" : "chevron.right").foregroundStyle(entry.status == "completed" ? TeenTheme.ice : TeenTheme.muted) } } }
}

struct PremiumExerciseView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workout: Training
    let index: Int
    @State private var replace = false
    @State private var dragOffset: CGFloat = 0
    @State private var showingSkipUndo = false
    @State private var isExpandedNotes = false
    @State private var isExpandedHistory = true
    private let skipThreshold: CGFloat = -80
    private let minimumDrag: CGFloat = 55
    var body: some View {
        let session = store.current(workout); let entry = session.exercises[index]; let exercise = store.exercise(entry.actualID, workoutID: workout.id)
        ScrollView { VStack(spacing: 16) { hero(exercise, session: session); setCard(entry); actionRow(entry); history(entry); notes(entry); Button(index + 1 < session.exercises.count ? "Сохранить и далее" : "К списку") { advance(session) }.font(.headline).frame(maxWidth: .infinity).padding(.vertical, 15).foregroundStyle(TeenTheme.ink).background(TeenTheme.lime, in: Capsule()).buttonStyle(TeenPressStyle()); Button(entry.status == "skipped" ? "Вернуть упражнение" : "Пропустить упражнение") { if entry.status == "skipped" { recover() } else { skip() } }.font(.caption.weight(.medium)).foregroundStyle(entry.status == "skipped" ? TeenTheme.lime : .red) }.padding(20).padding(.bottom, 120) }
            .background(TeenTheme.ink)
            .navigationBarTitleDisplayMode(.inline)
            .offset(x: dragOffset)
            .simultaneousGesture(
                DragGesture(minimumDistance: minimumDrag)
                    .onChanged { value in
                        let translation = value.translation.width
                        if translation < 0 && abs(translation) > 10 {
                            dragOffset = max(translation, skipThreshold)
                        }
                    }
                    .onEnded { value in
                        if value.translation.width < skipThreshold {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                dragOffset = 0
                            }
                            skip()
                        } else {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.8)) {
                                dragOffset = 0
                            }
                        }
                    }
            )
            .overlay(
                HStack {
                    Spacer()
                    if dragOffset < -20 {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.red)
                            .font(.title2)
                            .padding(.trailing, 20)
                    }
                }
            )
            .confirmationDialog("Заменить упражнение", isPresented: $replace) {
                ForEach(Catalog.all.filter { $0.id != entry.exerciseID }) { item in
                    Button(item.title) { store.mutate { $0.exercises[index].actualID = item.id } }
                }
            }
            .alert("Упражнение пропущено", isPresented: $showingSkipUndo) {
                Button("Отменить пропуск") {
                    store.recoverExercise(at: index)
                    showingSkipUndo = false
                }
                Button("ОК", role: .cancel) {}
            } message: { Text("Вы можете вернуть это упражнение позже в списке тренировки") }
    }
    private func hero(_ exercise: Exercise, session: Session) -> some View { TeenCard { VStack(spacing: 12) { ZStack { Circle().stroke(TeenTheme.raised, lineWidth: 6); Circle().trim(from: 0, to: session.exercises.isEmpty ? 0 : Double(index + 1) / Double(session.exercises.count)).stroke(TeenTheme.ice, style: StrokeStyle(lineWidth: 6, lineCap: .round)).rotationEffect(.degrees(-90)); Image(uiImage: exerciseUIImage(exercise.image, imageData: exercise.imageData)).resizable().scaledToFill().frame(width: 92, height: 92).clipShape(Circle()) }.frame(width: 108, height: 108); Text(exercise.title.uppercased()).font(.headline).multilineTextAlignment(.center); Text("Тренировка · упражнение \(index + 1)").font(.caption).foregroundStyle(TeenTheme.muted) } .frame(maxWidth: .infinity) } }
    private func setCard(_ entry: ExerciseLog) -> some View { TeenCard { VStack(alignment: .leading, spacing: 12) { TeenSectionTitle("подходы", detail: "вес · повторы"); ForEach(entry.sets.indices, id: \.self) { row in setRow(entry.sets[row], row: row, totalCount: entry.sets.count) }; HStack { Button { store.mutate { $0.exercises[index].sets.append(SetLog()) } } label: { Label("Подход", systemImage: "plus").font(.subheadline.weight(.bold)).foregroundStyle(TeenTheme.lime) }; Spacer(); if entry.sets.count > 2 { Button("Удалить") { store.mutate { $0.exercises[index].sets.removeLast() } }.foregroundStyle(.red).font(.caption) } } } } }
    private func setRow(_ set: SetLog, row: Int, totalCount: Int) -> some View {
        return HStack(spacing: 8) {
            Text("\(row + 1)").font(.caption.weight(.bold)).frame(width: 30, height: 30).background(set.skipped ? Color.red.opacity(0.16) : TeenTheme.lime.opacity(0.12), in: Circle()).foregroundStyle(set.skipped ? .red : TeenTheme.lime)
            TextField("кг", text: Binding(get: { set.weight }, set: { value in store.mutate { s in s.exercises[index].sets[row].weight = value } })).keyboardType(.decimalPad).multilineTextAlignment(.center).padding(10).background(TeenTheme.raised, in: Capsule()).contentShape(Rectangle())
            TextField("раз", text: Binding(get: { set.reps }, set: { value in store.mutate { $0.exercises[index].sets[row].reps = value } })).keyboardType(.numberPad).multilineTextAlignment(.center).padding(10).background(TeenTheme.raised, in: Capsule()).contentShape(Rectangle())
            if totalCount > 1 {
                Button { store.mutate { $0.exercises[index].sets.remove(at: row) } } label: {
                    Image(systemName: "minus.circle.fill").font(.caption.weight(.bold)).frame(width: 34, height: 34).foregroundStyle(.red).background(Color.red.opacity(0.14), in: Circle())
                }.buttonStyle(PlainButtonStyle())
            } else if set.skipped {
                Button { store.mutate { $0.exercises[index].sets[row].skipped.toggle() } } label: {
                    Image(systemName: set.skipped ? "xmark" : "checkmark").font(.caption.weight(.bold)).frame(width: 34, height: 34).foregroundStyle(set.skipped ? .red : TeenTheme.lime).background((set.skipped ? Color.red : TeenTheme.lime).opacity(0.14), in: Circle())
                }.buttonStyle(PlainButtonStyle())
            }
        }
    }
    private func actionRow(_ entry: ExerciseLog) -> some View { HStack(spacing: 10) { Button { replace = true } label: { action("Заменить", icon: "arrow.triangle.2.circlepath") }; NavigationLink { PremiumHistoryView(exerciseID: entry.exerciseID) } label: { action("История", icon: "clock.arrow.circlepath") } } }
    private func action(_ text: String, icon: String) -> some View { VStack(spacing: 6) { Image(systemName: icon); Text(text).font(.caption2.weight(.semibold)) }.foregroundStyle(.white).frame(maxWidth: .infinity).padding(.vertical, 12).background(TeenTheme.surface, in: RoundedRectangle(cornerRadius: 16)).overlay(RoundedRectangle(cornerRadius: 16).stroke(TeenTheme.line)) }
    private func notes(_ entry: ExerciseLog) -> some View {
        return TeenCard { VStack(alignment: .leading, spacing: 4) {
            Button {
                isExpandedNotes.toggle()
            } label: {
                HStack {
                    Text("Техника выполнения").font(.subheadline.weight(.semibold))
                    Spacer()
                    Image(systemName: isExpandedNotes ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TeenTheme.muted)
                }
            }
            if isExpandedNotes {
                TextEditor(text: Binding(get: { store.exerciseInstruction(for: entry, workoutID: workout.id) ?? store.exercise(entry.actualID, workoutID: workout.id).technique }, set: { store.setExerciseInstruction($0, for: entry, workoutID: workout.id) })).scrollContentBackground(.hidden).frame(minHeight: 100).padding(6).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 10))
                Text("Подсказка для безопасного выполнения. Выбирай комфортный вес и диапазон движения.").font(.caption2).foregroundStyle(TeenTheme.muted)
            }
        } }
    }
    private func history(_ entry: ExerciseLog) -> some View {
        let latest = store.exerciseHistory(for: entry.exerciseID).first
        return TeenCard {
            VStack(alignment: .leading, spacing: 6) {
                Button {
                    isExpandedHistory.toggle()
                } label: {
                    HStack {
                        Text("Предыдущая тренировка").font(.subheadline.weight(.semibold))
                        Spacer()
                        Image(systemName: isExpandedHistory ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TeenTheme.muted)
                    }
                }
                if isExpandedHistory {
                    if let latest {
                        ForEach(Array(latest.log.sets.enumerated()), id: \.offset) { i, set in
                            HStack(spacing: 6) {
                                Text("подход \(i + 1)").font(.system(size: 9, weight: .bold)).foregroundStyle(TeenTheme.muted)
                                Spacer()
                                Text("\(set.weight) кг").font(.caption.weight(.semibold)).monospacedDigit()
                                Text("\(set.reps) повт.").font(.caption.weight(.semibold)).monospacedDigit()
                            }
                            .padding(.horizontal, 8).padding(.vertical, 4)
                            .background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 8))
                        }
                    }
                } else {
                    Text("Показать подходы").font(.caption2).foregroundStyle(TeenTheme.muted)
                }
            }
        }
    }
    private func advance(_ session: Session) { store.mutate { $0.exercises[index].status = "completed"; $0.current = min(index + 1, $0.exercises.count - 1) }; dismiss() }
    private func skip() {
        store.mutate { $0.exercises[index].status = "skipped"; $0.current = min(index + 1, $0.exercises.count - 1) }
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
        showingSkipUndo = true
    }
    private func recover() {
        store.recoverExercise(at: index)
        let generator = UINotificationFeedbackGenerator()
        generator.notificationOccurred(.success)
    }
}

struct PremiumHistoryView: View { @Environment(Store.self) private var store; let exerciseID: String; var body: some View { List(store.records.filter { $0.exercises.contains { $0.exerciseID == exerciseID } }) { record in VStack(alignment: .leading) { Text(record.name).font(.headline); Text(record.date.ruLong).foregroundStyle(.secondary).font(.caption) } }.navigationTitle("История") } }

struct PremiumProgressView: View {
    @Environment(Store.self) private var store
    var body: some View {
        NavigationStack { ScrollView(showsIndicators: false) { VStack(spacing: 16) {
            header
            if store.records.isEmpty {
                TeenCard { TeenEmpty(icon: "list.bullet.rectangle", title: "Пока нет тренировок", detail: "Заверши тренировку — она появится здесь с полным списком подходов.") }
            } else {
                ForEach(store.records) { record in
                    NavigationLink { PremiumWorkoutDetailScreen(record: record) } label: { workoutHistoryCard(record) }.buttonStyle(TeenPressStyle())
                }
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 112) }.toolbar(.hidden, for: .navigationBar) }
    }
    private var header: some View { Text("прогресс").font(.system(.largeTitle, design: .rounded, weight: .bold)).multilineTextAlignment(.center) }
    private func workoutHistoryCard(_ record: Record) -> some View {
        let nonSkippedExercises = record.exercises.filter { $0.status != "skipped" }
        _ = nonSkippedExercises.filter { exercise in
            exercise.sets.contains { !$0.skipped && !$0.weight.isEmpty && !$0.reps.isEmpty }
        }
        _ = record.exercises.filter { $0.status == "skipped" }
        let weekdays = ["воскресенье", "понедельник", "вторник", "среда", "четверг", "пятница", "суббота"]
        let workoutDay = weekdays[Calendar.current.component(.weekday, from: record.date) - 1]
        return TeenCard { ZStack {
            Text(workoutDay).font(.headline).frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center)
            HStack(spacing: 14) {
                Image(systemName: "figure.strengthtraining.traditional").font(.title2).foregroundStyle(TeenTheme.lime).frame(width: 48, height: 48).background(TeenTheme.lime.opacity(0.12), in: Circle())
                Spacer()
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(TeenTheme.muted)
            }
        }.frame(maxWidth: .infinity, minHeight: 48) }
    }
}

struct PremiumWorkoutDetailScreen: View {
    @Environment(Store.self) private var store
    let record: Record
    @State private var showingDeleteConfirmation = false
    var body: some View {
        ScrollView(showsIndicators: false) { VStack(spacing: 16) {
            headerCard
            TeenSectionTitle("выполненные упражнения")
            if completedExercises.isEmpty { TeenCard { TeenEmpty(icon: "dumbbell", title: "Упражнений не было", detail: "В этой тренировке все упражнения были пропущены.") } }
            ForEach(completedExercises) { log in exerciseDetail(log) }
            if !skipped.isEmpty {
                TeenSectionTitle("пропущенные упражнения")
                ForEach(skipped) { log in skippedCard(log) }
            }
            TeenSectionTitle("действия")
            HStack(spacing: 12) {
                Button("Удалить тренировку") { showingDeleteConfirmation = true }.foregroundStyle(.red).font(.headline)
                Spacer()
            }
            .confirmationDialog("Удалить тренировку", isPresented: $showingDeleteConfirmation) {
                Button("Удалить", role: .destructive) { deleteRecord() }
                Button("Отмена", role: .cancel) { }
            } message: { Text("Тренировка будет безвозвратно удалена из истории.") }
        }.padding(20).padding(.bottom, 112) }.background(TeenTheme.ink).navigationTitle(record.name).navigationBarTitleDisplayMode(.inline)
    }
    private func deleteRecord() {
        store.records.removeAll { $0.id == record.id }
        store.save()
    }
    private var completedExercises: [ExerciseLog] {
        record.exercises.filter { exercise in
            exercise.status != "skipped" &&
            exercise.sets.contains { !$0.skipped && !$0.weight.isEmpty && !$0.reps.isEmpty }
        }
    }
    private var skipped: [ExerciseLog] { record.exercises.filter { $0.status == "skipped" } }
    private var totalSets: Int { completedExercises.reduce(0) { $0 + $1.sets.filter { !$0.skipped && !$0.weight.isEmpty && !$0.reps.isEmpty }.count } }
    private var headerCard: some View {
        TeenCard { VStack(alignment: .leading, spacing: 6) {
            Text(record.name).font(.title2.bold())
            Text(record.date.ruLong).font(.subheadline).foregroundStyle(TeenTheme.muted)
        } }
    }
    private func exerciseDetail(_ log: ExerciseLog) -> some View {
        let working = log.sets.enumerated().filter { !$0.element.skipped }
        return TeenCard { VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(uiImage: exerciseUIImage(Catalog.e(log.actualID).image)).resizable().scaledToFill().frame(width: 40, height: 40).clipShape(Circle())
                Text(Catalog.e(log.actualID).title).font(.headline)
            }
            ForEach(working, id: \.offset) { i, set in
                HStack(spacing: 8) {
                    Text("\(i + 1)").font(.caption.weight(.bold)).frame(width: 26, height: 26).background(TeenTheme.lime.opacity(0.12), in: Circle()).foregroundStyle(TeenTheme.lime)
                    Text("\(set.weight) кг").font(.subheadline.weight(.semibold)).monospacedDigit()
                    Spacer()
                    Text("\(set.reps) повторений").font(.caption).foregroundStyle(TeenTheme.muted)
                }
                .padding(6).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 10))
            }
        } }
    }
    private func skippedCard(_ log: ExerciseLog) -> some View {
        TeenCard { HStack(spacing: 12) {
            Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 3) {
                Text(Catalog.e(log.actualID).title).font(.subheadline.weight(.semibold))
                Text("Пропущено в этой тренировке").font(.caption).foregroundStyle(TeenTheme.muted)
            }
            Spacer()
        } }
    }
}

struct PremiumStatisticsView: View {
    @Environment(Store.self) private var store
    @State private var selectedExercise: Exercise?
    @State private var selectedMetric: MetricType = .weight
    @State private var showExerciseSheet = false
    @State private var searchQuery = ""
    enum MetricType: String, CaseIterable { case weight = "Вес", tonnage = "Тоннаж", sets = "Подходы" }
    @State private var selectedGroup: String? = nil
    var body: some View {
        NavigationStack { ScrollView(showsIndicators: false) { VStack(spacing: 16) {
            header
            AIInsightsSection()
            exerciseSelector
            if let ex = selectedExercise {
                metricPicker
                if hasData(for: ex) { chartSection(for: ex) } else { noDataSection() }
                summaryCards(for: ex)
            } else {
                overallSummaryCards
            }
            waterSection
            measureChart(kind: "weight", title: "вес", tint: TeenTheme.lime)
        }.frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 112) }.toolbar(.hidden, for: .navigationBar) }
    }
    private var header: some View { Text("статистика").font(.system(.largeTitle, design: .rounded, weight: .bold)).multilineTextAlignment(.center) }
    private var exerciseSelector: some View {
        let currentTitle = selectedExercise.map { $0.title } ?? "Все упражнения"
        return TeenCard { VStack(alignment: .leading, spacing: 10) {
            TeenSectionTitle("упражнение")
            Button {
                showExerciseSheet = true
            } label: {
                HStack {
                    Text(currentTitle).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    Spacer()
                    Image(systemName: "chevron.down").font(.caption).foregroundStyle(TeenTheme.muted)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(maxWidth: .infinity)
                .background(TeenTheme.ink.opacity(0.5), in: Capsule())
            }.buttonStyle(TeenPressStyle())
        } }
        .sheet(isPresented: $showExerciseSheet) {
            exerciseSelectionSheet
        }
    }
    private var exerciseSelectionSheet: some View {
        NavigationStack {
            List {
                allExercisesSection
                exercisesListSection
            }
            .scrollContentBackground(.hidden)
            .background(TeenTheme.ink)
            .listRowSeparator(.hidden)
            .safeAreaInset(edge: .top) { groupFilter }
            .navigationTitle("Упражнение")
            .searchable(text: $searchQuery, prompt: "Найти упражнение")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { showExerciseSheet = false } } }
        }
    }
    
    private var allExercisesSection: some View {
        Section("Все упражнения") {
            Button { selectedExercise = nil; showExerciseSheet = false } label: {
                HStack {
                    Text("Все упражнения").foregroundStyle(.primary)
                    Spacer()
                    if selectedExercise == nil { Image(systemName: "checkmark").foregroundStyle(TeenTheme.lime) }
                }
            }
        }
    }
    
    private var muscleGroups: [String] { Array(Set(Catalog.all.map(\.muscleGroup))).sorted() }
    /// Недавние упражнения: уникальные, от самых свежих тренировок, без дублей.
    private var recentExercises: [Exercise] {
        var seen = Set<String>()
        let ids = store.records.flatMap { $0.exercises.map(\.actualID) }.filter { seen.insert($0).inserted }
        return ids.prefix(5).compactMap { id in Catalog.all.first { $0.id == id } }
    }
    /// Строгая фильтрация: группа (если выбрана) AND совпадение запроса по названию или группе.
    private var filteredExercises: [Exercise] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        return Catalog.all.filter { ex in
            (selectedGroup == nil || ex.muscleGroup == selectedGroup) &&
            (q.isEmpty || ex.title.localizedCaseInsensitiveContains(q) || ex.muscleGroup.localizedCaseInsensitiveContains(q))
        }
    }
    private var groupFilter: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip("Все", active: selectedGroup == nil) { selectedGroup = nil }
                ForEach(muscleGroups, id: \.self) { group in
                    filterChip(group.capitalized, active: selectedGroup == group) { selectedGroup = group }
                }
            }
            .padding(.horizontal, 16).padding(.vertical, 10)
        }
        .background(TeenTheme.ink)
    }
    private func filterChip(_ title: String, active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(active ? TeenTheme.ink : .primary)
                .padding(.horizontal, 14).padding(.vertical, 8)
                .background(active ? TeenTheme.lime : TeenTheme.raised, in: Capsule())
                .overlay(Capsule().stroke(active ? Color.clear : TeenTheme.line, lineWidth: 1))
        }.buttonStyle(TeenPressStyle())
    }
    private func exerciseRow(_ ex: Exercise) -> some View {
        Button { selectedExercise = ex; showExerciseSheet = false } label: {
            HStack(spacing: 12) {
                Image(uiImage: exerciseUIImage(ex.image)).resizable().scaledToFill().frame(width: 40, height: 40).clipShape(Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(ex.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                    Text(ex.muscleGroup.capitalized).font(.caption).foregroundStyle(TeenTheme.muted)
                }
                Spacer()
                if selectedExercise?.id == ex.id { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(TeenTheme.lime) }
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(TeenTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(TeenTheme.line, lineWidth: 1))
        }
        .buttonStyle(TeenPressStyle())
        .listRowBackground(Color.clear)
        .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
    }
    private var exercisesListSection: some View {
        Group {
            if searchQuery.isEmpty && selectedGroup == nil && !recentExercises.isEmpty {
                Section("Недавние") {
                    ForEach(recentExercises) { exerciseRow($0) }
                }
            }
            Section(selectedGroup?.capitalized ?? "Все группы") {
                if filteredExercises.isEmpty {
                    Text("Ничего не найдено").foregroundStyle(.secondary)
                }
                ForEach(filteredExercises) { exerciseRow($0) }
            }
        }
    }

    
    private var metricPicker: some View {
        Picker("Показатель", selection: $selectedMetric) {
            ForEach(MetricType.allCases, id: \.self) { m in Text(m.rawValue).tag(m) }
        }.pickerStyle(.segmented)
    }
    private func hasData(for exercise: Exercise) -> Bool {
        store.exerciseHistory(for: exercise.id).count > 1
    }
    private func noDataSection() -> some View {
        TeenCard { TeenEmpty(icon: "chart.line.flattrend.xyaxis", title: "Мало данных", detail: "Нужно минимум 2 тренировки с этим упражнением для построения графика.") }
    }
    private func chartSection(for exercise: Exercise) -> some View {
        let history = store.exerciseHistory(for: exercise.id)
        return TeenCard { VStack(alignment: .leading, spacing: 12) {
            TeenSectionTitle("прогрессия", detail: selectedMetric.rawValue.lowercased())
            if history.isEmpty {
                Text("Нет выполнений").font(.caption).foregroundStyle(TeenTheme.muted)
            } else {
                Chart {
                    ForEach(history, id: \.record.id) { item in
                        let y = metricValue(for: item.log, type: selectedMetric)
                        LineMark(x: .value("Дата", item.record.date), y: .value(selectedMetric.rawValue, y))
                            .foregroundStyle(TeenTheme.lime).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        PointMark(x: .value("Дата", item.record.date), y: .value(selectedMetric.rawValue, y))
                            .foregroundStyle(TeenTheme.lime)
                    }
                }
                .frame(height: 180)
                .chartXAxis {
                    AxisMarks(values: .automatic(desiredCount: 4)) { value in
                        if let date = value.as(Date.self) { AxisValueLabel { Text(date.ruShort) } }
                    }
                }
                .chartYAxis { AxisMarks(position: .leading) }
            }
        } }
    }
    private func metricValue(for log: ExerciseLog, type: MetricType) -> Double {
        let working = log.sets.filter { !$0.skipped && !$0.weight.isEmpty && !$0.reps.isEmpty && Int($0.reps) != nil }
        switch type {
        case .weight:
            return working.compactMap { Double($0.weight.replacingOccurrences(of: ",", with: ".")) }.max() ?? 0
        case .tonnage:
            return working.reduce(0) { $0 + (Double($1.weight.replacingOccurrences(of: ",", with: ".")) ?? 0) * (Double($1.reps) ?? 0) }
        case .sets:
            return Double(working.count)
        }
    }
    private func summaryCards(for exercise: Exercise) -> some View {
        let history = store.exerciseHistory(for: exercise.id)
        let latestWeight = history.first.map { metricValue(for: $0.log, type: .weight) }
        let bestTonnage = history.map { metricValue(for: $0.log, type: .tonnage) }.max()
        return HStack(spacing: 8) {
            CompactMetric(title: "последний вес", value: latestWeight.map { "\($0.formatted(.number.precision(.fractionLength(0...0)))) кг" } ?? "—", icon: "dumbbell", tint: TeenTheme.lime)
            CompactMetric(title: "лучший тоннаж", value: bestTonnage.map { "\($0.formatted(.number.precision(.fractionLength(0...0)))) кг·повт." } ?? "—", icon: "trophy", tint: TeenTheme.lime)
        }
    }
    /// Общая статистика по всем упражнениям (когда упражнение не выбрано).
    private var overallSummaryCards: some View {
        let logs = store.records.flatMap { $0.exercises }
        let totalTonnage = logs.reduce(0) { $0 + metricValue(for: $1, type: .tonnage) }
        return HStack(spacing: 8) {
            CompactMetric(title: "тренировок", value: "\(store.records.count)", icon: "list.bullet.rectangle", tint: TeenTheme.lime)
            CompactMetric(title: "общий тоннаж", value: "\(totalTonnage.formatted(.number.precision(.fractionLength(0...0)))) кг·повт.", icon: "trophy", tint: TeenTheme.lime)
        }
    }
    private func waterDays() -> [WaterDay] {
        (0..<7).compactMap { offset in
            guard let date = Calendar.current.date(byAdding: .day, value: offset - 6, to: Date()) else { return nil }
            let formatter = DateFormatter(); formatter.dateFormat = "yyyy-MM-dd"; formatter.timeZone = .current
            let day = formatter.string(from: date)
            return store.water.first { $0.day == day } ?? WaterDay(day: day, ml: 0)
        }
    }
    private var waterSection: some View {
        let days = waterDays()
        return TeenCard { VStack(alignment: .leading, spacing: 12) { TeenSectionTitle("вода", detail: "7 дней"); Chart(days, id: \.day) { day in BarMark(x: .value("День", String(day.day.suffix(2))), y: .value("Мл", day.ml)).foregroundStyle(day.day == store.today ? TeenTheme.ice : TeenTheme.ice.opacity(0.35)).cornerRadius(5).annotation(position: .top) { if day.ml > 0 { Text("\(day.ml)").font(.caption2).foregroundStyle(TeenTheme.muted) } } }.frame(maxWidth: .infinity).frame(height: 170).chartYAxis { AxisMarks(position: .leading) } } }
    }
    private func measureChart(kind: String, title: String, tint: Color) -> some View {
        let values = store.measures.filter { $0.kind == kind && $0.date >= Calendar.current.date(byAdding: .month, value: -12, to: Date())! }.sorted { $0.date < $1.date }
        return TeenCard { VStack(alignment: .leading, spacing: 12) { TeenSectionTitle(title, detail: "12 месяцев"); if values.isEmpty { TeenEmpty(icon: kind == "weight" ? "scalemass" : "ruler", title: "Нет измерений", detail: "Добавь \(title), чтобы увидеть настоящую динамику.") } else { Chart(values) { value in AreaMark(x: .value("Дата", value.date), y: .value("Значение", value.value)).foregroundStyle(LinearGradient(colors: [tint.opacity(0.35), .clear], startPoint: .top, endPoint: .bottom)); LineMark(x: .value("Дата", value.date), y: .value("Значение", value.value)).foregroundStyle(tint).lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round)); PointMark(x: .value("Дата", value.date), y: .value("Значение", value.value)).foregroundStyle(tint) }.frame(maxWidth: .infinity).frame(height: 170).chartXAxis { AxisMarks { value in if let date = value.as(Date.self) { AxisValueLabel { Text(date.ruShort) } } } }.chartYAxis { AxisMarks(position: .leading) } } } }
    }
}

struct PremiumSettingsView: View {
    private enum AIKeyAvailability: Equatable {
        case missing
        case present
        case unknown
    }
    private enum AIKeyMutation: Equatable {
        case overwrite
        case delete
    }
    @Environment(Store.self) private var store
    @Environment(AIConsentStore.self) private var aiConsentStore
    @AppStorage("aiCoachEnabled") private var aiCoachEnabled = false
    @AppStorage(TeenTheme.monochromeKey) private var isMonochrome = false
    @AppStorage(HomeCardVisibility.weightKey) private var showHomeWeight = true
    @AppStorage(HomeCardVisibility.heightKey) private var showHomeHeight = true
    @AppStorage(HomeCardVisibility.waterKey) private var showHomeWater = true
    @AppStorage(HomeCardVisibility.creatineKey) private var showHomeCreatine = true
    @AppStorage(HomeCardVisibility.oneTimeTasksKey) private var showHomeOneTimeTasks = true
    @AppStorage(HomeCardVisibility.recurringTasksKey) private var showHomeRecurringTasks = true
    private let aiKeyStore: AIKeyStore = AIKeychainStore()
    @State private var aiKeyInput = ""
    @State private var aiKeyAvailability: AIKeyAvailability = .unknown
    @State private var aiKeyStatus = "Проверка локального состояния не выполнена"
    @State private var aiKeyStatusIsError = false
    @State private var pendingAIKeyMutation: AIKeyMutation?
    @State private var importing = false
    @State private var shareURL: URL?
    @State private var confirmClear = false
    @State private var message: String?
    @State private var presentsAIConsent = false
    @State private var isAISettingsExpanded = false
    @State private var isThemeExpanded = false
    @State private var isHomeExpanded = false
    @State private var isDataExpanded = false
    @State private var isRemindersExpanded = false
    @State private var isInfoExpanded = false
    @State private var customModel = ""
    private var providerBinding: Binding<AIProvider> {
        Binding(get: { AIConfiguration.currentProvider },
                set: { AIConfiguration.currentProvider = $0 })
    }
    var body: some View {
        NavigationStack { ScrollView(showsIndicators: false) { VStack(spacing: 16) {
            HStack { VStack(alignment: .leading, spacing: 4) { Text("настройки").font(.system(.largeTitle, design: .rounded, weight: .bold)) }; Spacer() }
            NavigationLink { WorkoutLibraryView() } label: {
                HStack(spacing: 13) {
                    VStack(alignment: .leading, spacing: 3) { Text("Тренировки").font(.headline) }
                    Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(TeenTheme.muted)
                }
                .padding(14).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 18)).overlay(RoundedRectangle(cornerRadius: 18).stroke(TeenTheme.line))
            }.buttonStyle(TeenPressStyle())
            Button {
                withAnimation { isAISettingsExpanded.toggle() }
            } label: {
                HStack {
                    TeenSectionTitle("teenage coach")
                    Spacer()
                    Image(systemName: isAISettingsExpanded ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TeenTheme.muted)
                }
            }.buttonStyle(TeenPressStyle())
            if isAISettingsExpanded { aiSettingsCard }
            collapsibleTitle("тема", isExpanded: $isThemeExpanded)
            if isThemeExpanded {
                TeenCard { VStack(alignment: .leading, spacing: 12) {
                    Picker("Тема", selection: $isMonochrome) { Text("цветная").tag(false); Text("ч/б").tag(true) }
                        .pickerStyle(.segmented)
                } }
            }
            collapsibleTitle("главная", isExpanded: $isHomeExpanded)
            if isHomeExpanded {
                TeenCard { VStack(spacing: 2) {
                    homeToggleRow("Вес", icon: "scalemass.fill", tint: TeenTheme.lime, isOn: $showHomeWeight)
                    divider
                    homeToggleRow("Рост", icon: "ruler.fill", tint: TeenTheme.ice, isOn: $showHomeHeight)
                    divider
                    homeToggleRow("Вода", icon: "drop.fill", tint: TeenTheme.ice, isOn: $showHomeWater)
                    divider
                    homeToggleRow("Креатин", icon: "pills.fill", tint: TeenTheme.lime, isOn: $showHomeCreatine)
                    divider
                    homeToggleRow("Разовые задачи", icon: "checklist", tint: TeenTheme.ice, isOn: $showHomeOneTimeTasks)
                    divider
                    homeToggleRow("Регулярные задачи", icon: "repeat", tint: TeenTheme.lime, isOn: $showHomeRecurringTasks)
                } }
            }
            collapsibleTitle("данные", isExpanded: $isDataExpanded)
            if isDataExpanded {
                TeenCard { VStack(spacing: 2) { settingButton("Экспорт JSON", detail: "", icon: "square.and.arrow.up", tint: TeenTheme.ice) { shareURL = store.export(); if shareURL == nil { message = "Не удалось создать копию" } }; divider; settingButton("Вставить копию из буфера", detail: "", icon: "doc.on.clipboard", tint: TeenTheme.ice) { importClipboard() }; divider; settingButton("Очистить все данные", detail: "", icon: "trash", tint: .red) { confirmClear = true } } }
            }
            collapsibleTitle("напоминания", isExpanded: $isRemindersExpanded)
            if isRemindersExpanded {
                TeenCard { HStack(spacing: 13) { Image(systemName: "drop.badge.clock").foregroundStyle(TeenTheme.ice).font(.title3).frame(width: 38, height: 38).background(TeenTheme.ice.opacity(0.12), in: Circle()); VStack(alignment: .leading, spacing: 4) { Text("Вода").font(.headline); Text("Каждые 2 часа · 09:00–23:00").font(.caption).foregroundStyle(TeenTheme.muted) }; Spacer(); Toggle("Вода", isOn: Binding(get: { store.reminders }, set: { store.reminders = $0; store.save(); Task { await store.schedule() } })).labelsHidden().tint(TeenTheme.ice) } }
                TeenCard { HStack(spacing: 13) { Image(systemName: "pills.fill").foregroundStyle(TeenTheme.lime).font(.title3).frame(width: 38, height: 38).background(TeenTheme.lime.opacity(0.12), in: Circle()); VStack(alignment: .leading, spacing: 4) { Text("Креатин").font(.headline); Text("Напоминание в \(store.creatineHour):00").font(.caption).foregroundStyle(TeenTheme.muted) }; Spacer(); Toggle("Напоминание", isOn: Binding(get: { store.creatineReminder }, set: { store.creatineReminder = $0; store.save(); Task { await store.scheduleCreatine() } })).labelsHidden().tint(TeenTheme.lime) } }
                if store.creatineReminder {
                    Picker("Время", selection: Binding(get: { store.creatineHour }, set: { store.creatineHour = $0; store.save(); Task { await store.scheduleCreatine() } })) {
                        ForEach(6...22, id: \.self) { h in Text("\(h):00").tag(h) }
                    }
                    .pickerStyle(.wheel)
                    .frame(maxHeight: 120)
                    .background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 14))
                    .padding(.top, 8)
                }
            }
            collapsibleTitle("информация", isExpanded: $isInfoExpanded)
            if isInfoExpanded {
                TeenCard { VStack(spacing: 8) { Text("focus").font(.headline).multilineTextAlignment(.center); Text("Приложение локальное. teenage coach безопасен и использует ваш личный API-ключ").font(.caption).foregroundStyle(TeenTheme.muted).multilineTextAlignment(.center); Link(destination: URL(string: "https://t.me/sellyou4ss")!) { Label("Telegram разработчика", systemImage: "paperplane.fill").font(.subheadline.weight(.semibold)).foregroundStyle(TeenTheme.ice).multilineTextAlignment(.center) } } }
            }
        }.frame(maxWidth: .infinity).padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 112) }.toolbar(.hidden, for: .navigationBar)
            .task { refreshAIKeyStatus() }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
                do { let url = try result.get(); let accessed = url.startAccessingSecurityScopedResource(); defer { if accessed { url.stopAccessingSecurityScopedResource() } }; try store.restore(Data(contentsOf: url)); message = "Копия импортирована"; Task { await store.scheduleAll() } } catch { message = "Не удалось импортировать: \(error.localizedDescription)" }
            }
            .confirmationDialog("Удалить все пользовательские данные?", isPresented: $confirmClear, titleVisibility: .visible) { Button("Удалить данные", role: .destructive) { store.clear() }; Button("Отмена", role: .cancel) { } } message: { Text("История тренировок, измерения, вода, инструкции и активная тренировка будут удалены.") }
            .sheet(item: Binding(get: { shareURL.map { ShareItem(url: $0) } }, set: { shareURL = $0?.url })) { ActivityView(url: $0.url) }
            .alert("Информация", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) { Button("ОК") { message = nil } } message: { Text(message ?? "") }
            .sheet(isPresented: $presentsAIConsent) {
                AIConsentSheet(requiredCategories: [], initialCategories: aiConsentStore.consentedCategories)
                    .environment(aiConsentStore)
            }
        }
    }
    private func collapsibleTitle(_ title: String, isExpanded: Binding<Bool>) -> some View {
        Button {
            withAnimation { isExpanded.wrappedValue.toggle() }
        } label: {
            HStack {
                TeenSectionTitle(title)
                Spacer()
                Image(systemName: isExpanded.wrappedValue ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(TeenTheme.muted)
            }
        }.buttonStyle(TeenPressStyle())
    }
    private var aiSettingsCard: some View {
        TeenCard {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Включить teenage coach", isOn: $aiCoachEnabled).tint(TeenTheme.lime)
                Button("Изменить категории") { presentsAIConsent = true }
                    .font(.caption.weight(.semibold)).foregroundStyle(TeenTheme.lime)
                
                Picker("Провайдер", selection: providerBinding) {
                    ForEach(AIProvider.allCases, id: \.self) { provider in
                        Text(provider.name).tag(provider)
                    }
                }
                .pickerStyle(.segmented)
                
                if providerBinding.wrappedValue == .openRouter {
                    TextField("Модель (например, openrouter/free)", text: $customModel)
                        .textContentType(.password)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(12)
                        .background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                }
                
                SecureField(aiKeyAvailability == .present ? "Новый ключ для замены" : "API-ключ", text: $aiKeyInput)
                    .textContentType(.password)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(12)
                    .background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 12))
                if aiKeyAvailability == .unknown {
                    Text("Неизвестно, сохранён ли ключ. Повторите проверку или подтвердите действие с предупреждением.")
                        .font(.caption).foregroundStyle(TeenTheme.muted)
                    HStack {
                        Button("Перезаписать…") { pendingAIKeyMutation = .overwrite }
                            .buttonStyle(.borderedProminent).tint(TeenTheme.lime)
                            .disabled(aiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        Button("Удалить ключ…", role: .destructive) { pendingAIKeyMutation = .delete }
                    }
                } else {
                    HStack {
                        Button(aiKeyAvailability == .present ? "Заменить ключ" : "Сохранить ключ") { saveAIKey() }
                            .buttonStyle(.borderedProminent).tint(TeenTheme.lime)
                            .disabled(aiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        if aiKeyAvailability == .present {
                            Button("Удалить", role: .destructive) { pendingAIKeyMutation = .delete }
                        }
                    }
                }
                HStack(spacing: 8) {
                    Image(systemName: aiKeyStatusIsError ? "exclamationmark.circle.fill" : (aiKeyAvailability == .present ? "checkmark.circle.fill" : (aiKeyAvailability == .missing ? "key.slash" : "questionmark.circle.fill")))
                        .foregroundStyle(aiKeyStatusIsError ? .red : (aiKeyAvailability == .present ? TeenTheme.lime : TeenTheme.muted))
                    Text(aiKeyStatus).font(.caption).foregroundStyle(aiKeyStatusIsError ? .red : TeenTheme.muted)
                    Spacer()
                }
            }
        }
        .confirmationDialog(
            pendingAIKeyMutation == .overwrite ? "Перезаписать API-ключ?" : "Удалить API-ключ?",
            isPresented: Binding(get: { pendingAIKeyMutation != nil }, set: { if !$0 { pendingAIKeyMutation = nil } }),
            titleVisibility: .visible
        ) {
            if pendingAIKeyMutation == .overwrite {
                Button("Перезаписать ключ", role: .destructive) { saveAIKey() }
                    .disabled(aiKeyInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            } else if pendingAIKeyMutation == .delete {
                Button("Удалить ключ", role: .destructive) { deleteAIKey() }
            }
            Button("Отмена", role: .cancel) { pendingAIKeyMutation = nil }
        } message: {
            Text("Состояние Keychain неизвестно из-за ошибки. Перезапись заменит возможный сохранённый ключ; удаление безвозвратно удалит его, если он существует.")
        }
    }
    private func refreshAIKeyStatus() {
        do {
            aiKeyAvailability = try aiKeyStore.containsKey() ? .present : .missing
            aiKeyStatus = aiKeyAvailability == .present ? "API-ключ сохранён в Keychain" : "API-ключ отсутствует"
            aiKeyStatusIsError = false
        } catch {
            aiKeyAvailability = .unknown
            aiKeyStatus = errorMessage(for: error)
            aiKeyStatusIsError = true
        }
    }
    private func saveAIKey() {
        do {
            try aiKeyStore.save(key: aiKeyInput)
            aiKeyInput = ""
            pendingAIKeyMutation = nil
            refreshAIKeyStatus()
        } catch {
            aiKeyAvailability = .unknown
            aiKeyStatus = errorMessage(for: error)
            aiKeyStatusIsError = true
        }
    }
    private func deleteAIKey() {
        do {
            try aiKeyStore.deleteKey()
            aiKeyInput = ""
            pendingAIKeyMutation = nil
            refreshAIKeyStatus()
        } catch {
            aiKeyAvailability = .unknown
            aiKeyStatus = errorMessage(for: error)
            aiKeyStatusIsError = true
        }
    }
    private func errorMessage(for error: Error) -> String {
        (error as? AIKeychainError)?.userMessage ?? "Не удалось проверить защищённое хранилище."
    }
    private var divider: some View { Rectangle().fill(TeenTheme.line).frame(height: 1).padding(.leading, 52) }
    private func homeToggleRow(_ title: String, icon: String, tint: Color, isOn: Binding<Bool>) -> some View {
        HStack(spacing: 13) {
            Image(systemName: icon).foregroundStyle(tint).font(.title3).frame(width: 38, height: 38).background(tint.opacity(0.12), in: Circle())
            Text(title).font(.subheadline.weight(.semibold))
            Spacer()
            Toggle(title, isOn: isOn).labelsHidden().tint(tint)
        }
        .padding(.vertical, 5)
    }
    private func importClipboard() {
        guard let text = UIPasteboard.general.string, let data = text.data(using: .utf8) else {
            message = "В буфере обмена нет JSON-текста резервной копии"
            return
        }
        do {
            try store.restore(data)
            message = "Копия импортирована из буфера обмена"
            Task { await store.schedule() }
        } catch {
            message = "Не удалось импортировать: \(error.localizedDescription)"
        }
    }
    private func settingButton(_ title: String, detail: String, icon: String, tint: Color, action: @escaping () -> Void) -> some View { Button(action: action) { HStack(spacing: 13) { Image(systemName: icon).foregroundStyle(tint).frame(width: 38, height: 38).background(tint.opacity(0.13), in: Circle()); VStack(alignment: .leading, spacing: 3) { Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white); if !detail.isEmpty { Text(detail).font(.caption).foregroundStyle(TeenTheme.muted) } }; Spacer(); Image(systemName: "chevron.right").font(.caption).foregroundStyle(TeenTheme.muted) }.padding(.vertical, 5) }.buttonStyle(TeenPressStyle()) }
}
// MARK: - Workout library
struct WorkoutLibraryView: View {
    @Environment(Store.self) private var store
    @State private var editing: CustomWorkout?
    @State private var creatingExercise = false
    var body: some View {
        ScrollView { VStack(spacing: 14) {
            ForEach(store.editableWorkouts) { workout in
                let displayName = workout.sourceID.flatMap { sourceID in
                    Catalog.workouts.first(where: { $0.id == sourceID })?.title
                } ?? workout.name
                Button { editing = workout } label: {
                    HStack(spacing: 14) {
                Image(systemName: "calendar").font(.title2).foregroundStyle(TeenTheme.lime).frame(width: 48, height: 48).background(TeenTheme.lime.opacity(0.12), in: RoundedRectangle(cornerRadius: 14))
                        VStack(alignment: .leading, spacing: 5) { Text(displayName).font(.headline); Text("\(workout.exercises.count) упражнений").font(.caption).foregroundStyle(TeenTheme.muted).lineLimit(2) }
                        Spacer(); Image(systemName: "chevron.right").foregroundStyle(TeenTheme.muted)
                    }.padding(16).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(TeenTheme.line))
                }.buttonStyle(TeenPressStyle())
            }
        }.padding(20).padding(.bottom, 30) }
        .background(TeenTheme.ink.ignoresSafeArea()).navigationTitle("Тренировки").toolbar { ToolbarItem(placement: .topBarTrailing) { Menu { Button("Новая тренировка", systemImage: "dumbbell") { editing = CustomWorkout(name: "") }; Button("Добавить упражнение", systemImage: "plus") { creatingExercise = true } } label: { Image(systemName: "plus") } } }
        .sheet(item: $editing) { workout in WorkoutEditorView(workout: workout).environment(store).id(workout.id) }
        .sheet(isPresented: $creatingExercise) { ExerciseEditorView(exercise: nil) { store.saveExercise($0) }.environment(store).presentationDetents([.medium, .large]) }
    }
}

struct WorkoutEditorView: View {
    @Environment(Store.self) private var store
    @Environment(\.dismiss) private var dismiss
    let workout: CustomWorkout?
    @State private var name: String
    @State private var exercises: [CustomExercise]
    @State private var exerciseEditor: CustomExercise?
    @State private var showExercise = false
    @State private var showPicker = false
    @State private var replacingExerciseIndex: Int?

    init(workout: CustomWorkout) {
        self.workout = workout.name.isEmpty ? nil : workout
        _name = State(initialValue: workout.name)
        _exercises = State(initialValue: workout.exercises)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    editorCard(title: "Название") {
                        TextField("Название тренировки", text: $name)
                            .font(.body)
                            .padding(14)
                            .background(TeenTheme.ink, in: RoundedRectangle(cornerRadius: 14))
                    }
                    editorCard(title: "Упражнения") {
                        VStack(spacing: 0) {
                            ForEach(Array(exercises.enumerated()), id: \.element.id) { index, exercise in
                                HStack(spacing: 10) {
                                  Button { exerciseEditor = exercise; showExercise = true } label: {
                                    HStack(spacing: 12) {
                                        Text(String(format: "%02d", index + 1)).font(.caption.monospacedDigit().weight(.semibold)).foregroundStyle(TeenTheme.muted).frame(width: 28)
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(exercise.name).font(.subheadline.weight(.semibold)).foregroundStyle(.white).fixedSize(horizontal: false, vertical: true).multilineTextAlignment(.leading)
                                            Text("\(exercise.sets) подхода · \(exercise.muscleGroup)").font(.caption).foregroundStyle(TeenTheme.muted).fixedSize(horizontal: false, vertical: true)
                                        }
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .layoutPriority(1)
                                        Spacer()
                                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(TeenTheme.muted)
                                    }.padding(.vertical, 13)
                                  }.buttonStyle(.plain)
                                  Button { replacingExerciseIndex = index; showPicker = true } label: { Label("Заменить", systemImage: "arrow.triangle.2.circlepath").font(.caption.weight(.semibold)).foregroundStyle(TeenTheme.lime).padding(.horizontal, 10).padding(.vertical, 8).background(TeenTheme.ink, in: Capsule()) }.buttonStyle(.plain).accessibilityLabel("Заменить упражнение \(exercise.name)")
                                  Menu {
                                      if index > 0 {
                                          Button("Переместить выше", systemImage: "arrow.up") { exercises.swapAt(index, index - 1) }
                                      }
                                      if index + 1 < exercises.count {
                                          Button("Переместить ниже", systemImage: "arrow.down") { exercises.swapAt(index, index + 1) }
                                      }
                                      Button("Удалить упражнение", systemImage: "trash", role: .destructive) { exercises.remove(at: index) }
                                  } label: {
                                      Image(systemName: "ellipsis.circle").font(.title3).foregroundStyle(TeenTheme.muted).padding(.leading, 2)
                                  }
                                }
                                if index < exercises.count - 1 { Divider().overlay(TeenTheme.line) }
                            }
                            Button { showPicker = true } label: {
                                Label("Добавить упражнение", systemImage: "plus").font(.subheadline.weight(.semibold)).foregroundStyle(TeenTheme.lime).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 14)
                            }
                        }
                    }
                }.padding(20).padding(.bottom, 30)
            }
            .background(TeenTheme.ink.ignoresSafeArea())
            .navigationTitle(workout == nil ? "Новая тренировка" : "Редактирование")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { save() }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty) }
            }
            .sheet(isPresented: $showExercise) {
                ExerciseEditorView(exercise: exerciseEditor) { value in
                    if let i = exercises.firstIndex(where: { $0.id == value.id }) { exercises[i] = value }
                }.environment(store).id(exerciseEditor?.id).presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showPicker) {
                CatalogExercisePicker { choice in
                    var value = choice.custom ?? CustomExercise(sourceID: choice.id, name: choice.title, muscleGroup: choice.muscleGroup, technique: TechniqueGuide.instruction(for: choice.id))
                    let targetIndex = replacingExerciseIndex.flatMap { exercises.indices.contains($0) ? $0 : nil }
                    if let targetIndex {
                        value.id = exercises[targetIndex].id
                        exercises[targetIndex] = value
                    } else {
                        if exercises.contains(where: { $0.id == value.id }) { value.id = UUID() }
                        exercises.append(value)
                    }
                    replacingExerciseIndex = nil
                    showPicker = false
                }.environment(store).presentationDetents([.medium, .large])
            }
        }
    }

    private func editorCard<Content: View>(title: String, detail: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.headline)
                if let detail { Text(detail).font(.caption).foregroundStyle(TeenTheme.muted) }
            }
            content()
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(TeenTheme.line))
    }

    private func save() {
        store.saveWorkout(CustomWorkout(id: workout?.id ?? UUID(), sourceID: workout?.sourceID, name: name.trimmingCharacters(in: .whitespacesAndNewlines), exercises: exercises))
        dismiss()
    }
}

struct ExerciseEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    let original: CustomExercise?
    let onSave: (CustomExercise) -> Void
    @State private var name: String
    @State private var group: String
    @State private var technique: String
    @State private var sets: Int
    @State private var imageData: Data?
    @State private var selectedPhoto: PhotosPickerItem?
    @State private var showReplacement = false

    init(exercise: CustomExercise?, onSave: @escaping (CustomExercise) -> Void) {
        original = exercise; self.onSave = onSave
        _name = State(initialValue: exercise?.name ?? "")
        _group = State(initialValue: exercise?.muscleGroup ?? "")
        _technique = State(initialValue: exercise?.technique ?? "")
        _sets = State(initialValue: exercise?.sets ?? 3)
        _imageData = State(initialValue: exercise?.imageData)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    editorCard(title: "Основное") {
                        labeledField("Название", text: $name, hint: "Например, тяга блока")
                        labeledField("Группа мышц", text: $group, hint: "Например, спина")
                        VStack(alignment: .leading, spacing: 8) {
                            fieldLabel("Количество подходов")
                            Stepper("\(sets) подхода", value: $sets, in: 1...12).padding(12).background(TeenTheme.ink, in: RoundedRectangle(cornerRadius: 14))
                        }
                    }
                    editorCard(title: "Техника") {
                        TextField("Описание выполнения", text: $technique, axis: .vertical).lineLimit(4...9).padding(13).background(TeenTheme.ink, in: RoundedRectangle(cornerRadius: 14))
                    }
                    editorCard(title: "Фото", detail: "Можно выбрать изображение из галереи") {
                        if let imageData, let image = UIImage(data: imageData) {
                            Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 190).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 14))
                            Button("Удалить фото", role: .destructive) { self.imageData = nil }
                        }
                        PhotosPicker(selection: $selectedPhoto, matching: .images) {
                            Label(imageData == nil ? "Выбрать фото" : "Заменить фото", systemImage: "photo").font(.subheadline.weight(.semibold)).foregroundStyle(TeenTheme.lime).frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    if original != nil {
                        Button { showReplacement = true } label: { Label("Выбрать существующее упражнение", systemImage: "arrow.triangle.2.circlepath").font(.subheadline.weight(.semibold)).foregroundStyle(TeenTheme.lime).frame(maxWidth: .infinity).padding(15).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 16)) }
                    }
                }.padding(20).padding(.bottom, 30)
            }
            .background(TeenTheme.ink.ignoresSafeArea())
            .navigationTitle("Упражнение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Готово") {
                        onSave(CustomExercise(id: original?.id ?? UUID(), sourceID: original?.sourceID, name: name.trimmingCharacters(in: .whitespacesAndNewlines), muscleGroup: group, technique: technique, sets: sets, imageData: imageData))
                        dismiss()
                    }.disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .onChange(of: selectedPhoto) { _, item in
                Task {
                    guard let data = try? await item?.loadTransferable(type: Data.self), let image = UIImage(data: data) else { return }
                    if let compressed = compressedPhotoData(image) { imageData = compressed }
                }
            }
            .sheet(isPresented: $showReplacement) {
                CatalogExercisePicker { choice in
                    name = choice.title; group = choice.muscleGroup
                    technique = choice.custom?.technique ?? TechniqueGuide.instruction(for: choice.id)
                    imageData = choice.custom?.imageData
                    onSave(CustomExercise(id: original?.id ?? UUID(), sourceID: choice.id, name: name, muscleGroup: group, technique: technique, sets: sets, imageData: imageData))
                    dismiss()
                }.environment(store).presentationDetents([.medium, .large])
            }
        }
    }

    private func editorCard<Content: View>(title: String, detail: String? = nil, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 4) { Text(title).font(.headline); if let detail { Text(detail).font(.caption).foregroundStyle(TeenTheme.muted) } }
            content()
        }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(TeenTheme.raised, in: RoundedRectangle(cornerRadius: 20)).overlay(RoundedRectangle(cornerRadius: 20).stroke(TeenTheme.line))
    }

    private func labeledField(_ title: String, text: Binding<String>, hint: String) -> some View {
        VStack(alignment: .leading, spacing: 8) { fieldLabel(title); TextField(hint, text: text).padding(13).background(TeenTheme.ink, in: RoundedRectangle(cornerRadius: 14)) }
    }

    private func fieldLabel(_ title: String) -> some View { Text(title).font(.caption.weight(.medium)).foregroundStyle(TeenTheme.muted) }

    private func compressedPhotoData(_ image: UIImage) -> Data? {
        for dimension: CGFloat in [1800, 1400, 1000, 700] {
            let photo = image.preparingThumbnail(of: CGSize(width: dimension, height: dimension)) ?? image
            for quality: CGFloat in [0.82, 0.74, 0.66, 0.58, 0.5, 0.42, 0.35] {
                if let data = photo.jpegData(compressionQuality: quality), data.count <= 1_500_000 { return data }
            }
        }
        return nil
    }
}
struct CatalogExercisePicker: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Store.self) private var store
    let onPick: (ExerciseChoice) -> Void
    private var allChoices: [ExerciseChoice] {
        var choices = store.customExercises.map { ExerciseChoice(id: $0.sourceID ?? "custom-\($0.id.uuidString)", title: $0.name, muscleGroup: $0.muscleGroup, custom: $0) }
        choices += store.editableWorkouts.flatMap(\.exercises).map { ExerciseChoice(id: $0.sourceID ?? "custom-\($0.id.uuidString)", title: $0.name, muscleGroup: $0.muscleGroup, custom: $0) }
        choices += Catalog.all.map { ExerciseChoice(id: $0.id, title: $0.title, muscleGroup: $0.muscleGroup, custom: nil) }
        var seen = Set<String>()
        return choices.filter { seen.insert($0.title.trimmingCharacters(in: .whitespacesAndNewlines).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: .current)).inserted }
    }
    var body: some View { NavigationStack { List { ForEach(Array(allChoices.enumerated()), id: \.offset) { _, choice in row(choice) } } .navigationTitle("Выбрать упражнение") .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } } } }
    private func row(_ choice: ExerciseChoice) -> some View { Button { onPick(choice); dismiss() } label: { HStack { Image(systemName: "circle.grid.2x2.fill").foregroundStyle(TeenTheme.lime); Text(choice.title); Spacer(); Text(choice.muscleGroup).font(.caption).foregroundStyle(.secondary) } } }
}
struct ExerciseChoice { let id: String; let title: String; let muscleGroup: String; let custom: CustomExercise? }
