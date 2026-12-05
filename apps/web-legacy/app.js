const { createApp } = Vue
const clockFormat = new Intl.DateTimeFormat('en-US', { hour12: false, hour: '2-digit', minute: '2-digit', second: '2-digit' });
const dateFormat = new Intl.DateTimeFormat('en-US', { weekday: 'long', month: 'short', day: 'numeric' });
const weekDateFormat = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
const healthDateFormat = new Intl.DateTimeFormat('en-CA', { year: 'numeric', month: '2-digit', day: '2-digit' });

const ProgressBars = {
    props: ['metrics'],
    template: `<div class="progress-bars">
        <div v-for="metric in metrics" :key="metric.kind" class="progress-meter" :class="metric.kind">
            <div class="progress-label"><span>{{ metric.label }}</span><b>{{ metric.percent == null ? '—' : metric.percent + '%' }}</b></div>
            <div class="progress-track" role="progressbar" :aria-label="metric.label" :aria-valuenow="metric.percent"
                 :aria-valuetext="metric.percent == null ? 'Unavailable' : metric.percent + '%'">
                <span :style="{width: (metric.percent ?? 0) + '%'}"></span>
            </div>
        </div>
    </div>`,
};

createApp({
    mixins: [windowsDisplay, raceDashboard],
    components: { ArchiveProgress: window.ArchiveProgress, HealthJournal: window.HealthJournal, DataSettings: window.DataSettings, TaskPlanner: window.TaskPlanner, GoofyAssistant: window.GoofyAssistant, CloudAuthGate: window.CloudAuthGate, RaceTrack, RaceBreakdown, ProgressBars },
    data() {
        return {
            authMode: 'local',
            authUser: null,
            authRequired: false,
            usesNativeTheme: Boolean(window.goofyNativeTheme),
            browserTheme: document.documentElement.dataset.theme,
            currentTime: '',
            currentDate: '',
            training: { day: null, today: [], tomorrow: null, exercise_weights: {} },
            trainingPending: null,
            previewNextTraining: false,
            weightEditor: null,
            weightSaving: null,
            missionMenuOpen: false,
            healthSlot: null,
            assistantContext: null,
            assistantParent: null,
            healthAction: null,
            tasks: [],
            
            selectedTask: null,
            modal: null,
            modalTrigger: null,
            
            newTask: { title: '', description: '', repeat_interval: '' },
            newSubTaskName: {}, // task_id -> title
            
            
            workoutsCompletedThisWeek: 0,
            yearlyWorkouts: 0,
            taskPoints: 0,
            totalWaterDays: 0,
            

            water: null,
            waterTapQueue: null,
            
            habits: [],
            shoppingItems: [],
            habitsTab: 'habits', // 'habits' or 'shopping'
            newShoppingName: '',
            newShoppingLevel: 1,
            newHabitTitle: '',
            newHabitKind: 'build',
            pendingHabit: null,
            reflection: '',
            reflectionSaved: false,
            reflectionLoaded: false,
            weeklyReview: null,
            todayDateStr: '',
            dayTimeProgress: 0,
            clockInterval: null,
            dashboardPending: null,
            clockMinute: 0,
        }
    },
    computed: {
        yearProgress() {
            const now = new Date(this.clockMinute * 60_000);
            const start = new Date(now.getFullYear(), 0, 1);
            const end = new Date(now.getFullYear() + 1, 0, 1);
            const percent = ((now - start) / (end - start)) * 100;
            return percent.toFixed(1);
        },
        incompleteTasksCount() {
            return this.tasks.filter(t => !t.completed).length;
        },
        progressMetrics() {
            const totals = this.displayOpen ? this.displayTotals : {
                task_points: this.taskPoints, yearly_workouts: this.yearlyWorkouts,
            };
            const percent = (value, target) => value == null ? null : Math.min(100, Math.max(0, value * 100 / target)).toFixed(1);
            return [
                {kind: 'year', label: 'Year progress', percent: this.yearProgress},
                {kind: 'personal', label: 'Your progress', percent: percent(totals?.task_points, 1000)},
                {kind: 'fitness', label: 'Fitness progress', percent: percent(totals?.yearly_workouts, 189)},
            ];
        },
        allTodaysWorkouts() {
            const previews = this.training.custom || {};
            const custom = this.tasks.filter(task => previews['custom-' + task.id]).map(task => {
                const slot = 'custom-' + task.id;
                const preview = previews[slot];
                const status = preview.status === 'pending' && task.completed ? 'completed' : preview.status;
                return { ...task, ...preview, slot, status, completed: status === 'completed' };
            });
            return [...this.training.today, ...custom];
        },
        todaysPlanOverallProgress() {
            const required = this.allTodaysWorkouts.filter(workout => !workout.optional);
            if (!required.length) return 0;
            return Math.round(required.filter(workout => workout.completed).length / required.length * 100);
        },
        pendingTraining() {
            return this.allTodaysWorkouts.filter(workout => !workout.completed && workout.status !== 'skipped');
        },
        nextUpQueue() {
            const queue = [];
            const morning = this.pendingTraining.find(w => w.slot === 'morning-water' || w.slot === 'first-spring');
            const creatine = this.pendingTraining.find(w => w.slot === 'creatine');
            const sessions = this.pendingTraining.filter(w =>
                w.kind !== 'reminder' && w.kind !== 'recovery'
            );

            if (morning) {
                queue.push({
                    kind: 'reminder',
                    slot: morning.slot,
                    label: 'Morning hydration',
                    title: 'Drink salt water',
                    actionLabel: 'Done',
                    exercises: [],
                    workout: morning,
                });
            }
            for (const w of sessions) {
                const exercises = this.workoutExercises(w);
                const headline = (w.title || 'Workout').split('·')[0].trim();
                queue.push({
                    kind: 'workout',
                    slot: w.slot,
                    label: exercises.length ? 'Working weights' : (w.optional ? 'Optional' : 'Training'),
                    title: headline,
                    actionLabel: exercises.length ? 'Log workout' : 'Log',
                    optional: Boolean(w.optional),
                    exercises,
                    workout: w,
                });
            }
            if (creatine) {
                queue.push({
                    kind: 'reminder',
                    slot: creatine.slot,
                    label: 'With water',
                    title: 'Drink creatine',
                    actionLabel: 'Done',
                    exercises: [],
                    workout: creatine,
                });
            }
            const bottleMl = this.water?.bottle_ml ?? 1500;
            const totalMl = this.water?.total_ml ?? 0;
            if (this.water && !this.waterAtBest && totalMl < bottleMl) {
                queue.push({
                    kind: 'water',
                    slot: 'daily-water',
                    label: `${this.waterAmount} / ${this.formatWaterAmount(bottleMl)} daily`,
                    title: 'Drink water',
                    actionLabel: '+' + (this.water.step_ml ?? 150) + ' mL',
                    exercises: [],
                    workout: null,
                });
            }
            return queue;
        },
        nextUpItem() {
            return this.nextUpQueue[this.previewNextTraining ? 1 : 0] || this.nextUpQueue[0] || null;
        },
        dashboardWorkout() {
            return this.pendingTraining[this.previewNextTraining ? 1 : 0] || this.pendingTraining[0];
        },
        regularTasks() {
            const days = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];
            return this.tasks.filter(t => {
                const isWorkout = days.some(d => this.isWorkoutForDay(t, d));
                const isProtocol = t.title.toLowerCase().startsWith('daily protocol');
                return !isWorkout && !isProtocol;
            });
        },
        waterBottleCount() {
            return this.water?.count ?? 0;
        },
        waterAtBest() {
            return this.water?.next_tier === null;
        },
        waterProgress() {
            if (this.waterAtBest) return 100;
            return this.water ? Math.round(this.water.partial_ml / this.water.bottle_ml * 100) : 0;
        },
        waterAmount() {
            return this.formatWaterAmount(this.water?.total_ml ?? 0);
        },
        waterSummary() {
            const parts = [`${this.waterAmount} logged`];
            if (this.water?.tier) parts.push(this.water.tier);
            if (this.water?.next_tier) {
                const next = this.water.next_tier;
                parts.push(`Next tier: ${next.name} at ${this.formatWaterAmount(next.total_ml)}`);
            }
            return parts.join(' · ');
        },
        waterTrackClass() {
            if (this.waterBottleCount === 0) return 'w-1.5 bg-ink/5 border border-ink/10';
            if (this.waterBottleCount === 1) return 'w-3 bg-indigo/10 border border-indigo/30 water-indigo-glow';
            if (this.waterBottleCount === 2) return 'w-5 bg-goldc/10 border border-goldc/40 water-gold-glow';
            return 'w-6 bg-goldc/20 border border-goldc/60 water-peak-glow';
        },
        waterFillClass() {
            if (this.waterBottleCount === 0) return 'bg-water';
            if (this.waterBottleCount === 1) return 'bg-indigo water-indigo-glow';
            if (this.waterBottleCount === 2) return 'bg-goldc water-gold-glow';
            return 'bg-goldc water-peak-glow';
        },
        inProgressTasks() {
            return this.actionableTasks
                .filter(t => Number(t.is_priority) === 1)
                .sort((a, b) => b.progress - a.progress)
                .slice(0, 4);
        },
        actionableTasks() {
            return this.regularTasks.filter(task => !task.completed && !task.schedule_paused &&
                (!task.occurrence || (task.occurrence.status === 'open' &&
                (!task.occurrence.day || task.occurrence.day <= this.todayDateStr))));
        },
        todaysDutiesTasks() {
            const inProgressIds = new Set(this.inProgressTasks.map(t => t.id));
            return this.actionableTasks.filter(t => !inProgressIds.has(t.id));
        },
        archivedTasks() {
            return this.regularTasks.filter(t => t.completed);
        },
        activeShoppingItems() {
            return this.shoppingItems.filter(i => !i.completed);
        },
        archivedShoppingItems() {
            return this.shoppingItems.filter(i => i.completed);
        }
    },
    watch: {
        'training.day'() { this.previewNextTraining = false; },
        'nextUpQueue.length'(length) { if (length < 2) this.previewNextTraining = false; },
    },
    mounted() {
        window.goofyReloadTasks = () => this.refreshDashboard();
        this.syncClock();
        this.bootSession();
        document.addEventListener('visibilitychange', this.syncClock);
        document.addEventListener('keydown', this.onEscape);
        document.addEventListener('click', this.dismissMissionMenu);
    },
    beforeUnmount() {
        clearInterval(this.clockInterval);
        document.removeEventListener('visibilitychange', this.syncClock);
        document.removeEventListener('keydown', this.onEscape);
        document.removeEventListener('click', this.dismissMissionMenu);
        delete window.goofyReloadTasks;
    },
    methods: {
        async bootSession() {
            try {
                const res = await fetch('/api/auth/session', { cache: 'no-store' });
                if (res.ok) {
                    const session = await res.json();
                    this.authMode = session.mode || 'local';
                    this.authUser = session.user || null;
                    this.authRequired = !session.authenticated;
                    if (this.authRequired) return;
                }
            } catch {}
            if (this.isWindows) this.startWindowsView();
            else this.refreshDashboard();
        },
        onAuthenticated(user) {
            this.authUser = user;
            this.authRequired = false;
            this.refreshDashboard();
        },
        onSignedOut() {
            this.modal = null;
            this.authUser = null;
            if (this.authMode === 'cloud') this.authRequired = true;
        },
        onEscape(event) {
            if (event.key !== 'Escape' || event.defaultPrevented) return;
            if (this.missionMenuOpen) {
                event.preventDefault();
                this.missionMenuOpen = false;
                this.$refs.missionLauncher?.focus();
                return;
            }
            if (!this.modal) return;
            event.preventDefault();
            this.closeModal();
        },
        dismissMissionMenu(event) {
            if (this.missionMenuOpen && !this.$refs.missionMenu?.contains(event.target)) this.missionMenuOpen = false;
        },
        openMissionAction(action) {
            const trigger = {currentTarget: this.$refs.missionLauncher};
            if (action === 'add') this.openPlanner(trigger);
            else this.openAssistant(trigger);
        },
        syncClock() {
            clearInterval(this.clockInterval);
            this.clockInterval = null;
            if (document.hidden) return;
            this.updateClock();
            this.clockInterval = this.displayOpen
                ? setTimeout(this.syncClock, 60000 - Date.now() % 60000)
                : setInterval(this.updateClock, 1000);
        },
        refreshDashboard() {
            if (this.dashboardPending) return this.dashboardPending;
            this.dashboardPending = this.apiCall('/api/dashboard').then(this.applyDashboard).catch(() => {
                // apiCall already displays the original error alert.
            }).finally(() => { this.dashboardPending = null; });
            return this.dashboardPending;
        },
        applyDashboard(data) {
            this.applyTasks(data.tasks);
            this.race = data.race;
            this.training = data.training ?? this.training;
            this.applyStats(data.stats);
            this.applyWater(data.water);
            this.habits = data.habits;
            this.shoppingItems = data.shopping_items;
        },
        async fetchHabits() {
            this.habits = await this.apiCall('/api/habits') || [];
        },
        async addHabit() {
            if (!this.newHabitTitle.trim()) return;
            await this.apiCall('/api/habits', 'POST', { title: this.newHabitTitle, kind: this.newHabitKind });
            this.newHabitTitle = '';
            this.fetchHabits();
        },
        async checkInHabit(habit) {
            if (this.pendingHabit !== null) return;
            this.pendingHabit = habit.id;
            try {
                const updated = await this.apiCall(`/api/habits/${habit.id}/check-in`, 'PUT', { checked: !habit.checked_today });
                Object.assign(habit, updated);
                await this.fetchRace();
            } finally { this.pendingHabit = null; }
        },
        async openReview(event) {
            this.openModal('review', event);
            this.reflectionSaved = false;
            this.reflectionLoaded = false;
            const record = await this.apiCall('/api/reflection');
            this.reflection = record.note;
            this.reflectionLoaded = true;
        },
        async saveReflection() {
            if (!this.reflectionLoaded) return;
            await this.apiCall('/api/reflection', 'PUT', { note: this.reflection });
            this.reflectionSaved = true;
        },
        openWeeklyReview(event) {
            this.weeklyReview = { record: null, note: '', drafts: {}, pending: false, saved: false, error: '' };
            this.openModal('weekly-review', event);
            return this.loadWeeklyReview();
        },
        formatWeekDate(date) {
            return weekDateFormat.format(new Date(`${date}T12:00:00`));
        },
        async loadWeeklyReview(week) {
            const review = this.weeklyReview;
            if (review.pending) return;
            if (review.record && review.note !== review.record.note) {
                review.drafts[review.record.week_start] = review.note;
            } else if (review.record) {
                delete review.drafts[review.record.week_start];
            }
            review.pending = true;
            review.error = '';
            this.carryTask = '';
            this.carryFeedback = '';
            try {
                const url = week ? `/api/weekly-review?week=${encodeURIComponent(week)}` : '/api/weekly-review';
                const record = await this.apiCall(url, 'GET', null, { showAlert: false });
                review.record = record;
                review.note = review.drafts[record.week_start] ?? record.note;
                review.saved = false;
            } catch (error) {
                review.error = `Could not load the weekly review. ${error.message}`;
            } finally {
                review.pending = false;
            }
        },
        async saveWeeklyReview() {
            const review = this.weeklyReview;
            if (!review.record || review.pending || review.note.trim() === review.record.note) return;
            const week = review.record.week_start;
            review.pending = true;
            review.error = '';
            try {
                const record = await this.apiCall(`/api/weekly-review?week=${encodeURIComponent(week)}`, 'PUT',
                    { note: review.note }, { showAlert: false });
                review.record = record;
                review.note = record.note;
                delete review.drafts[week];
                review.saved = true;
            } catch (error) {
                review.error = `Could not save the review note. ${error.message}`;
            } finally {
                review.pending = false;
            }
        },
        async deleteHabit(habitId) {
            await this.apiCall(`/api/habits/${habitId}`, 'DELETE');
            this.fetchHabits();
        },
        async logLapse(habit) {
            if (this.pendingHabit !== null) return;
            this.pendingHabit = habit.id;
            try {
                const updated = await this.apiCall(`/api/habits/${habit.id}/fumble`, 'POST', null, { showAlert: this.modal !== 'health' });
                Object.assign(habit, updated);
                await this.fetchStats();
            } finally {
                this.pendingHabit = null;
            }
        },
        async addHealthGoal(goal) {
            await this.dashboardPending;
            const habit = await this.apiCall(`/api/health/quit/${encodeURIComponent(goal)}`, 'PUT', null, { showAlert: false });
            const existing = this.habits.find(item => item.id === habit.id);
            if (existing) Object.assign(existing, habit);
            else this.habits.push(habit);
            return habit;
        },
        async saveWeight(day, kg, details = {}) {
            if (this.trainingPending !== null) throw new Error('A health entry is already being saved.');
            this.trainingPending = 'bodyweight';
            try {
                await this.dashboardPending;
                const entry = await this.apiCall(`/api/health/bodyweight/${day}`, 'PUT', { kg, ...details }, { showAlert: false });
                const readings = (this.training.bodyweight || []).filter(item => item.day !== day);
                if (entry.kg !== null) readings.push(entry);
                this.training.bodyweight = readings.sort((a, b) => a.day.localeCompare(b.day));
                return entry;
            } finally {
                this.trainingPending = null;
            }
        },
        async configureAthletePlan(details) {
            if (this.trainingPending !== null) throw new Error('A health entry is already being saved.');
            this.trainingPending = 'athlete-plan';
            try {
                await this.dashboardPending;
                const result = await this.apiCall('/api/health/athlete-plan', 'PUT', details, { showAlert: false });
                this.training = result.training;
                this.water = result.water;
            } finally {
                this.trainingPending = null;
            }
        },
        async saveRecovery(day, details) {
            if (this.trainingPending !== null) throw new Error('A health entry is already being saved.');
            this.trainingPending = 'recovery';
            try {
                await this.dashboardPending;
                const result = await this.apiCall(`/api/health/recovery/${day}`, 'PUT', details, { showAlert: false });
                if (this.training.daily_basics?.[day]) this.training.daily_basics[day].recovery = result.record;
            } finally {
                this.trainingPending = null;
            }
        },
        formatWaterAmount(ml) {
            return `${Number((ml / 1000).toFixed(2))} L`;
        },
        applyWater(next) {
            if (!next || (this.water && (next.date < this.water.date ||
                (next.date === this.water.date && next.total_ml < this.water.total_ml)))) return;
            this.water = next;
        },
        async drinkWater() {
            if (this.waterAtBest) return;
            const previous = this.waterTapQueue ?? Promise.resolve();
            const tap = previous.then(async () => {
                await this.dashboardPending;
                if (this.waterAtBest) return;
                const result = await this.apiCall('/api/water/tap', 'POST');
                this.applyWater(result);
                if (result.points_awarded) await Promise.all([this.fetchStats(), this.fetchRace()]);
            }).catch(() => {
                // The API helper already showed the error. Leave the saved fill unchanged.
            });
            this.waterTapQueue = tap;
            await tap;
            if (this.waterTapQueue === tap) this.waterTapQueue = null;
        },
        async fetchShoppingItems() {
            this.shoppingItems = await this.apiCall('/api/shopping') || [];
        },
        async addShoppingItem() {
            if (!this.newShoppingName.trim()) return;
            const level = parseInt(this.newShoppingLevel);
            if (level < 1 || level > 10) return;
            await this.apiCall('/api/shopping', 'POST', { name: this.newShoppingName, level: level });
            this.newShoppingName = '';
            this.newShoppingLevel = 1;
            this.fetchShoppingItems();
        },
        async deleteShoppingItem(id) {
            await this.apiCall(`/api/shopping/${id}`, 'DELETE');
            this.fetchShoppingItems();
        },
        async completeShoppingItem(id) {
            await this.apiCall(`/api/shopping/${id}/complete`, 'POST');
            this.fetchShoppingItems();
            this.fetchStats(); // Update taskPoints
        },
        async restoreShoppingItem(id) {
            await this.apiCall(`/api/shopping/${id}/restore`, 'POST');
            this.fetchShoppingItems();
            this.fetchStats();
        },
        updateClock() {
            const now = new Date();
            this.currentTime = clockFormat.format(now);
            const minute = Math.floor(now.getTime() / 60_000);
            if (minute === this.clockMinute) return;
            this.clockMinute = minute;
            this.currentDate = dateFormat.format(now);
            
            const year = now.getFullYear();
            const month = String(now.getMonth() + 1).padStart(2, '0');
            const day = String(now.getDate()).padStart(2, '0');
            const newDateStr = `${year}-${month}-${day}`;
            
            const healthRollover = this.training.athlete_plan && healthDateFormat.format(now) !== this.training.day;
            if (!this.displayOpen && !this.displayStarting &&
                ((this.todayDateStr && this.todayDateStr !== newDateStr) || healthRollover)) {
                this.refreshDashboard();
            }
            this.todayDateStr = newDateStr;
            
            const midnight = new Date(year, now.getMonth(), now.getDate());
            const tomorrow = new Date(year, now.getMonth(), now.getDate() + 1);
            this.dayTimeProgress = (now - midnight) / (tomorrow - midnight) * 100;
        },
        async apiCall(url, method = 'GET', body = null, { showAlert = true } = {}) {
            const options = {
                method,
                headers: {
                    'Content-Type': 'application/json'
                }
            };
            if (body) {
                options.body = JSON.stringify(body);
            }
            try {
                const response = await fetch(url, options);
                if (response.status === 401 && this.authMode === 'cloud') {
                    this.authRequired = true;
                    throw Object.assign(new Error('Authentication required.'), { status: 401 });
                }
                if (response.status === 423 && this.isWindows) {
                    this.showDisplay();
                    throw new Error('The tracker display is locked.');
                }
                if (!response.ok) {
                    const err = await response.json().catch(()=>({}));
                    throw Object.assign(new Error(err.error || 'Network response was not ok'), { status: response.status });
                }
                return await response.json();
            } catch (error) {
                console.error("API Error:", error);
                if (showAlert && !this.displayOpen && error.status !== 401) alert("Error: " + error.message);
                throw error;
            }
        },

        isWorkoutForDay(task, dayName) {
            const lower = (task.title || '').toLowerCase();
            return lower.includes(dayName) && (lower.includes('workout') || lower.includes('gym'));
        },
        isTrainingActivity(workout) {
            return workout.kind !== 'reminder' && workout.kind !== 'recovery';
        },
        openHealth(event, workout = null, action = null) {
            this.healthSlot = workout?.slot ?? null;
            this.healthAction = action;
            this.openModal('health', event);
        },

        openModal(name, event) {
            this.missionMenuOpen = false;
            this.confirmPause = false;
            this.modalTrigger = event?.currentTarget ?? document.activeElement;
            this.modal = name;
            this.$nextTick(() => this.$refs.closeButton?.focus());
        },

        openAssistant(event, context = null) {
            this.assistantContext = context;
            this.assistantParent = this.modal ? { name: this.modal, trigger: this.modalTrigger } : null;
            this.openModal('assistant', event);
        },

        closeModal() {
            if (!this.modal) return;
            const trigger = this.modalTrigger;
            if (this.modal === 'settings' || this.modal === 'year') {
                const control = this.modal === 'settings' ? 'archiveSettings' : 'archiveRace';
                this.modal = 'archive';
                this.modalTrigger = this.$refs.dashboardClock;
                this.$nextTick(() => this.$refs[control]?.focus());
                return;
            }
            if (this.modal === 'assistant' && this.assistantParent) {
                const parent = this.assistantParent;
                this.assistantParent = null;
                this.modal = parent.name;
                this.modalTrigger = parent.trigger;
                this.$nextTick(() => (trigger?.isConnected ? trigger : this.$refs.closeButton)?.focus());
                return;
            }
            this.modal = null;
            this.modalTrigger = null;
            this.selectedTask = null;
            this.$nextTick(() => {
                if (!this.modal) (trigger?.isConnected ? trigger : this.$refs.trainingCard)?.focus();
            });
        },

        exerciseSlug(name) {
            return String(name || '')
                .toLowerCase()
                .replace(/[^a-z0-9]+/g, '-')
                .replace(/^-|-$/g, '');
        },
        resolveWeightEntry(slug, name) {
            const map = this.training?.exercise_weights || {};
            const aliases = {
                'incline-dumbbell-press': ['incline-db-press'],
                'dumbbell-split-squat': ['db-split-squat'],
                'dumbbell-romanian-deadlift': ['db-rdl'],
                'dumbbell-bench-press': ['db-bench-press', 'bench-press'],
                'chest-supported-dumbbell-row': ['chest-supported-db-row'],
                'dumbbell-lateral-raise': ['db-lateral-raise'],
                'dumbbell-biceps-curl': ['biceps-curl'],
            };
            const nameSlug = this.exerciseSlug(name);
            const candidates = [slug, nameSlug, ...(aliases[slug] || []), ...(aliases[nameSlug] || [])].filter(Boolean);
            for (const c of candidates) {
                if (c in map) return { key: c, entry: map[c] };
            }
            return { key: slug || nameSlug, entry: null };
        },
        defaultWeightStep(key) {
            if (/leg-press|squat|deadlift/.test(key)) return 5;
            if (/dumbbell|db-|lateral|curl/.test(key)) return 2;
            return 2.5;
        },
        workoutExercises(workout) {
            if (!workout) return [];
            const raw = [];
            if (Array.isArray(workout.prescription) && workout.prescription.length) {
                for (const m of workout.prescription) {
                    if (m?.title) raw.push({ id: m.id, name: m.title });
                }
            } else if (Array.isArray(workout.steps)) {
                for (const step of workout.steps) {
                    if (typeof step !== 'string' || !step.includes(':')) continue;
                    if (/^(choose one|warm up|leave about|on weighted|when you reach)/i.test(step.trim())) continue;
                    const name = step.split(':')[0].trim();
                    if (name) raw.push({ id: this.exerciseSlug(name), name });
                }
            }
            return raw.map(item => {
                const { key, entry } = this.resolveWeightEntry(this.exerciseSlug(item.id || item.name), item.name);
                const weightKg = entry && entry.weight_kg !== undefined ? entry.weight_kg : null;
                const feel = entry?.feel || null;
                const stepKg = entry?.step_kg || this.defaultWeightStep(key);
                const nextWeight = weightKg !== null ? Math.round((weightKg + stepKg) * 100) / 100 : null;
                return {
                    key,
                    name: item.name,
                    weight_kg: weightKg,
                    feel,
                    step_kg: stepKg,
                    next_weight: nextWeight,
                };
            });
        },
        formatWeightLabel(kg) {
            if (kg === null || kg === undefined || kg === 0) return 'BW';
            return new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 }).format(kg) + ' kg';
        },
        openWeightEdit(ex) {
            this.weightEditor = {
                key: ex.key,
                step_kg: ex.step_kg,
                feel: ex.feel,
                value: ex.weight_kg == null ? '' : String(ex.weight_kg),
            };
        },
        async saveWeightEdit(ex) {
            if (!this.weightEditor || this.weightEditor.key !== ex.key || this.weightSaving) return;
            const raw = String(this.weightEditor.value ?? '').trim();
            const weightKg = raw === '' ? null : Number(raw);
            if (weightKg !== null && (!Number.isFinite(weightKg) || weightKg < 0 || weightKg > 500)) return;
            await this.persistExerciseWeight(ex.key, weightKg, ex.feel || 'solid', ex.step_kg);
            this.weightEditor = null;
        },
        async setExerciseFeel(ex, feel) {
            if (this.weightSaving) return;
            const nextFeel = ex.feel === feel ? null : feel;
            await this.persistExerciseWeight(ex.key, ex.weight_kg, nextFeel, ex.step_kg);
        },
        async bumpExerciseWeight(ex) {
            if (this.weightSaving || ex.weight_kg === null) return;
            const bumped = ex.next_weight ?? Math.round((ex.weight_kg + ex.step_kg) * 100) / 100;
            await this.persistExerciseWeight(ex.key, bumped, 'solid', ex.step_kg);
        },
        async persistExerciseWeight(exerciseKey, weightKg, feel, stepKg) {
            this.weightSaving = exerciseKey;
            try {
                const payload = {
                    exercise_key: exerciseKey,
                    weight_kg: weightKg,
                    ...(feel ? { feel } : {}),
                    ...(stepKg ? { step_kg: stepKg } : {}),
                };
                const res = await this.apiCall('/api/training/weights', 'PUT', payload);
                this.training = { ...this.training, exercise_weights: res.exercise_weights };
            } finally {
                this.weightSaving = null;
            }
        },
        workoutLeadMove(workout) {
            if (!workout) return { title: 'Workout', label: 'Training' };
            if (workout.prescription?.[0]?.title) {
                return { title: workout.prescription[0].title, label: workout.title };
            }
            const steps = Array.isArray(workout.steps) ? workout.steps : [];
            const exerciseStep = steps.find(step =>
                typeof step === 'string' &&
                step.includes(':') &&
                !/^choose one:/i.test(step) &&
                !/^warm up/i.test(step)
            );
            if (exerciseStep) {
                const lead = exerciseStep.split(':')[0].trim();
                return { title: lead, label: workout.title.split('·')[0].trim() };
            }
            if (workout.title && workout.title.includes('·')) {
                const parts = workout.title.split('·').map(p => p.trim()).filter(Boolean);
                return { title: parts[0], label: parts.slice(1).join(' · ') || 'Workout' };
            }
            return { title: workout.title || 'Workout', label: workout.optional ? 'Optional' : 'Workout' };
        },
        runNextUp(item, event) {
            if (!item) return;
            if (item.kind === 'water') {
                return this.drinkWater();
            }
            return this.changeDashboardWorkout(item.workout, 'complete', event);
        },
        changeDashboardWorkout(workout, action, event) {
            if (workout.slot === 'creatine' && this.training.athlete_plan) {
                this.openHealth(event);
                return;
            }
            if (this.isTrainingActivity(workout)) {
                this.openHealth(event, workout, action);
                return;
            }
            return this.saveWorkout(this.training.day, workout.slot, action);
        },
        async saveWorkout(day, slot, action, details = null, manual = false) {
            if (this.trainingPending !== null) throw new Error('A workout is being saved.');
            this.trainingPending = slot;
            try {
                await this.dashboardPending;
                const item = encodeURIComponent(slot);
                const path = manual ? `workouts/${item}` : `${item}/${action}`;
                const method = manual && action === 'undo' ? 'DELETE' : 'PUT';
                const result = await this.apiCall(`/api/training/${day}/${path}`, method, details, { showAlert: this.modal !== 'health' });
                this.training = result.training;
                if (result.tasks) this.applyTasks(result.tasks);
                this.applyStats(result.stats);
                await this.fetchRace();
            } finally {
                this.trainingPending = null;
            }
        },
        applyStats(stats) {
            this.workoutsCompletedThisWeek = stats.weekly_workouts;
            this.yearlyWorkouts = stats.yearly_workouts || 0;
            this.taskPoints = stats.task_points || 0;
            this.totalWaterDays = stats.total_water_days || 0;
        },
        async fetchStats() {
            this.applyStats(await this.apiCall('/api/stats'));
        },

        // --- Tasks ---
        applyTasks(tasks) {
            this.tasks = tasks;
            if (this.undoRaceTask && !tasks.some(t => t.id === this.undoRaceTask.id && t.completed &&
                t.occurrence?.key === this.undoRaceTask.occurrence_key)) this.undoRaceTask = null;
            if (this.selectedTask) {
                const selected = tasks.find(task => task.id === this.selectedTask.id);
                if (selected) this.selectedTask = selected;
                else this.closeModal();
            }
        },
        async fetchTasks() {
            this.applyTasks(await this.apiCall('/api/tasks'));
        },
        async refreshTasksAndStats() {
            await Promise.all([this.fetchTasks(), this.fetchStats(), this.fetchRace()]);
        },
        async setTaskCompletion(id, completed, includeSubtasks = false, occurrence = undefined) {
            try {
                await this.apiCall(`/api/tasks/${id}`, 'PUT', {
                    completed, progress: completed ? 100 : 0, include_subtasks: includeSubtasks,
                    expected_occurrence: occurrence
                });
            } finally {
                await this.refreshTasksAndStats();
            }
        },
        async addTask() {
            if (!this.newTask.title.trim()) return;
            const payload = { ...this.newTask };
            if (this.modal === 'task') payload.is_priority = true;
            if (payload.repeat_interval === '') payload.repeat_interval = null;
            await this.apiCall('/api/tasks', 'POST', payload);
            this.newTask.title = '';
            this.newTask.description = '';
            this.newTask.repeat_interval = '';
            this.fetchTasks();
            if (this.modal === 'task') this.closeModal();
        },
        async updateTaskProgress(task, includeSubtasks) {
            await this.setTaskCompletion(task.id, Boolean(task.completed), includeSubtasks);
        },
        async updateSubTask(_task, subTask) {
            await this.setTaskCompletion(subTask.id, Boolean(subTask.completed));
        },
        async deleteTask(id) {
            await this.apiCall(`/api/tasks/${id}`, 'DELETE');
            this.fetchTasks();
        },
        toggleTask(task, event) {
            this.selectedTask = task;
            this.openModal('detail', event);
        },
        async togglePriority(task) {
            task.is_priority = task.is_priority ? 0 : 1;
            await this.apiCall(`/api/tasks/${task.id}`, 'PUT', { is_priority: task.is_priority });
            this.fetchTasks();
        },

        // --- Sub Tasks ---
        async deleteSubTask(_parentTask, subId) {
            await this.apiCall(`/api/tasks/${subId}`, 'DELETE');
            await this.refreshTasksAndStats();
        },
        async completeNextSubTask(task) {
            const nextSub = task.sub_tasks.find(s => !s.completed);
            if (nextSub) {
                nextSub.completed = true;
                await this.updateSubTask(task, nextSub);
            }
        },
        async addSubTask(parentTask) {
            const title = this.newSubTaskName[parentTask.id];
            if (!title || !title.trim()) return;
            await this.apiCall('/api/tasks', 'POST', { title, parent_id: parentTask.id });
            this.newSubTaskName[parentTask.id] = '';
            await this.refreshTasksAndStats();
        }
    }
}).mount('#app')
