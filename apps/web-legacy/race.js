const trackerThemes = [
    { id: 'classic', name: 'Classic White' },
    { id: 'dark', name: 'Dark' },
    { id: 'cyberpunk', name: 'Cyberpunk' },
    { id: 'warm', name: 'Soft Warm' },
];

const raceNumber = new Intl.NumberFormat(undefined, { maximumFractionDigits: 1 });
function localDayString(date) {
    return [date.getFullYear(), String(date.getMonth() + 1).padStart(2, '0'), String(date.getDate()).padStart(2, '0')].join('-');
}
function paceAt(race, instant) {
    if (!race?.target) return 0;
    if (race.status !== 'active') return race.pace;
    const start = Date.parse(race.starts_at);
    const end = Date.parse(race.ends_at);
    if (!(end > start)) return race.pace || 0;
    return race.target * Math.max(0, Math.min(1, (instant - start) / (end - start)));
}

const RaceTrack = {
    props: { earned: Number, target: Number, pace: Number },
    computed: {
        scale() { return Math.max(1, this.target, this.earned); },
        gapText() {
            const gap = Math.round((this.earned - this.pace) * 10) / 10;
            if (!gap) return 'On pace';
            return raceNumber.format(Math.abs(gap)) + (gap > 0 ? ' ahead' : ' behind');
        },
    },
    methods: { format: value => raceNumber.format(value) },
    template: `
        <div class="race-track">
            <span class="race-heading"><strong>Weekly race</strong><span>{{ earned }} / {{ target }} pts</span></span>
            <span class="race-rail" aria-hidden="true">
                <i class="race-distance" :style="{width: (earned / scale * 100) + '%'}"></i>
                <i class="race-tick" :style="{left: (pace / scale * 100) + '%'}"></i>
                <i class="race-dot" :style="{left: (earned / scale * 100) + '%'}"></i>
            </span>
            <span class="race-legend"><span><i class="dot-key"></i>You {{ earned }}</span>
                <span><i class="tick-key"></i>Time {{ format(pace) }}</span><strong>{{ gapText }}</strong></span>
        </div>`,
};

const RaceBreakdown = {
    components: { RaceTrack },
    props: { race: Object },
    data: () => ({ selected: '' }),
    watch: { 'race.week_start'() { this.selected = ''; } },
    computed: {
        days() {
            const start = new Date(this.race.week_start + 'T12:00:00');
            const raceStart = Date.parse(this.race.starts_at);
            const duration = Date.parse(this.race.ends_at) - raceStart;
            const pacedThrough = raceStart + duration * Math.min(1, this.race.pace / this.race.target);
            const result = [];
            for (let offset = 0; offset < 7; offset++) {
                const day = localDayString(start);
                const events = this.race.contributions.filter(item => item.day === day);
                const sum = events.reduce((total, item) => total + item.amount, 0);
                const midnight = new Date(start.getFullYear(), start.getMonth(), start.getDate()).getTime();
                const tomorrow = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 1).getTime();
                const elapsed = Math.max(0, Math.min(tomorrow, pacedThrough) - Math.max(midnight, raceStart));
                const pace = duration > 0 ? this.race.target * elapsed / duration : 0;
                result.push({day, label: start.toLocaleDateString(undefined, {weekday:'short'}), sum, pace});
                start.setDate(start.getDate() + 1);
            }
            return result;
        },
        visible() {
            return this.race.contributions.filter(item => !this.selected || item.day === this.selected);
        },
        goals() {
            const totals = new Map();
            for (const entry of this.visible) {
                const name = entry.goal || ({habit: 'Habits', training: 'Training', water:'Water'}[entry.kind]) || 'Other actions';
                totals.set(name, (totals.get(name) || 0) + entry.amount);
            }
            return Array.from(totals).sort((a, b) => b[1] - a[1]);
        },
        maxDay() { return Math.max(1, ...this.days.map(d => Math.max(d.sum, d.pace))); },
    },
    template: `
        <section class="race-report" aria-label="Race contributions">
            <race-track :earned="race.earned" :target="race.target" :pace="race.pace"></race-track>
            <div class="race-days" aria-label="Filter contributions by day">
                <button type="button" v-for="d in days" :key="d.day" :aria-pressed="selected === d.day"
                    :aria-label="d.day + ', ' + d.sum + ' points, time ' + d.pace.toFixed(1)" @click="selected = selected === d.day ? '' : d.day">
                    <span class="race-day-column"><i :style="{height: (Math.max(0, d.sum) / maxDay * 100) + '%'}"></i>
                        <em v-if="d.pace > 0" :style="{bottom:(d.pace / maxDay * 100) + '%'}"></em></span>
                    <b>{{ d.sum }}</b><small>{{ d.label }}</small>
                </button>
            </div>
            <p class="chart-key">Daily points earned · Dashed line shows time’s pace</p>
            <div class="race-goals" v-if="goals.length">
                <span v-for="[name, amount] in goals" :key="name">{{ name }} <b>{{ amount }} pts</b></span>
            </div>
            <details class="race-ledger"><summary>Contributions · {{ visible.length }}</summary>
                <ul v-if="visible.length"><li v-for="entry in visible" :key="entry.id">
                    <span>{{ entry.title }} <small>{{ entry.day }}</small></span>
                    <b>{{entry.amount > 0 ? '+' : ''}}{{ entry.amount }}</b>
                </li></ul><p v-else>No contributions recorded for this period.</p>
            </details>
        </section>`,
};

const raceDashboard = {
    data() {
        return { race: null, raceTarget: 0, raceHealth: false, raceBusy: false, raceError: '',
            undoRaceTask: null, raceReminder: '', raceYear: new Date().getFullYear(), trackerThemes,
            carryTask: '', carryBusy: false, carryFeedback: '', confirmPause: false, addedExample: false };
    },
    computed: {
        livePace() { return paceAt(this.race, this.clockMinute * 60000); },
        raceWeeks() { return (this.race?.history || []).filter(week => week.week_start.startsWith(String(this.raceYear))); },
        raceYears() {
            return [...new Set([new Date().getFullYear(), ...(this.race?.history || []).map(w => Number(w.week_start.slice(0, 4)))])].sort((a, b) => b - a);
        },
        yearDistance() { return this.raceWeeks.reduce((total, week) => total + week.earned, 0); },
        yearTarget() { return this.raceWeeks.reduce((total, week) => total + week.target, 0); },
        yearGrid() {
            const start = new Date(this.raceYear, 0, 1, 12);
            start.setDate(start.getDate() + ((8 - start.getDay()) % 7));
            const result = [];
            const byDate = new Map(this.raceWeeks.map(week => [week.week_start, week]));
            while (start.getFullYear() === this.raceYear) {
                const day = localDayString(start);
                result.push(byDate.get(day) || {week_start: day, status:'unstarted'});
                start.setDate(start.getDate() + 7);
            }
            return result;
        },
        unfinishedRaceTasks() {
            return this.actionableTasks.filter(task => task.race_points > 0);
        },
    },
    methods: {
        async fetchRace() { this.race = await this.apiCall('/api/race'); },
        openRaceSetup(event) {
            this.raceTarget = this.race?.suggested_target || 10;
            this.raceHealth = false;
            this.raceError = '';
            this.addedExample = false;
            this.openModal('race-setup', event);
        },
        async useExampleWeek() {
            if (this.raceBusy) return;
            this.raceBusy = true;
            this.raceError = '';
            try {
                await this.apiCall('/api/planner/example-week', 'POST', {}, {showAlert:false});
                await this.refreshDashboard();
                this.raceTarget = this.race.suggested_target;
                this.addedExample = true;
            } catch (error) { this.raceError = error.message; }
            finally { this.raceBusy = false; }
        },
        async startRace() {
            if (this.raceBusy) return;
            this.raceBusy = true;
            this.raceError = '';
            try {
                this.race = await this.apiCall('/api/race/start', 'POST', {target:this.raceTarget, include_health:this.raceHealth}, {showAlert:false});
                this.undoRaceTask = null;
                this.raceReminder = 'Weekly race started';
                this.closeModal();
            } catch (error) { this.raceError = error.message; }
            finally { this.raceBusy = false; }
        },
        async pauseRace() {
            if (this.raceBusy) return;
            this.raceBusy = true;
            try {
                this.race = await this.apiCall('/api/race/pause', 'POST', {});
                this.undoRaceTask = null;
                this.closeModal();
            } finally { this.raceBusy = false; }
        },
        async carryForward() {
            const task = this.unfinishedRaceTasks.find(item => item.id === this.carryTask);
            if (!task || this.carryBusy) return;
            const nextMonday = new Date(this.race.week_start + 'T12:00:00');
            nextMonday.setDate(nextMonday.getDate() + 7);
            this.carryBusy = true;
            try {
                await this.apiCall('/api/planner/' + task.id + '/occurrence', 'PUT',
                    {key:task.occurrence.key, action:'move', day:localDayString(nextMonday)});
                this.carryFeedback = task.title + ' moved to ' + this.formatWeekDate(localDayString(nextMonday));
                this.carryTask = '';
                await this.refreshTasksAndStats();
            } finally { this.carryBusy = false; }
        },
        async changeNextAction(undo) {
            const task = undo ? this.undoRaceTask : this.race?.next_action;
            if (!task || this.raceBusy) return;
            this.raceBusy = true;
            try {
                await this.setTaskCompletion(task.id, !undo, true, task.occurrence_key);
                this.undoRaceTask = undo ? null : task;
                this.raceReminder = undo ? 'Completion undone' : task.title + ' completed';
            } finally { this.raceBusy = false; }
        },
        openPlanner(event) {
            this.openModal('planner', event);
            this.$nextTick(() => this.$refs.planner?.focusCapture());
        },
        openRaceWeek(event, week) {
            this.weeklyReview = { record: null, note: '', drafts: {}, pending: false, saved: false, error: '' };
            this.openModal('weekly-review', event);
            return this.loadWeeklyReview(week);
        },
        setBrowserTheme(value) {
            const theme = value === 'light' ? 'warm' : value;
            if (!trackerThemes.some(t => t.id === theme)) return;
            this.applyThemeChoice(theme);
            if (this.usesNativeTheme) window.webkit?.messageHandlers.trackerTheme?.postMessage(theme);
            else { try { localStorage.setItem('goofy-theme', theme); } catch {} }
        },
        applyThemeChoice(theme) {
            this.browserTheme = theme;
            document.documentElement.dataset.theme = theme;
        },
        navigateDashboard(event) {
            if (event.defaultPrevented || this.displayOpen || this.displayStarting) return;
            if (event.key.toLowerCase() === 'k' && (event.metaKey || event.ctrlKey) && !event.altKey && (!this.modal || this.modal === 'planner')) {
                event.preventDefault();
                if (this.modal === 'planner') this.$refs.planner?.focusCapture();
                else this.openPlanner();
            }
            if (event.key !== 'Tab' || !this.modal) return;
            const dialog = [...document.querySelectorAll('[role="dialog"]')].findLast(el => !el.inert && el.offsetWidth > 0);
            if (!dialog) return;
            const controls = [...dialog.querySelectorAll('a[href],button,input,textarea,select,summary,[tabindex="0"]')]
                .filter(el => !el.disabled && el.offsetWidth && el.getClientRects().length);
            if (!controls.length) return;
            if (event.shiftKey && document.activeElement === controls[0]) { event.preventDefault(); controls.at(-1).focus(); }
            else if (!event.shiftKey && document.activeElement === controls.at(-1)) { event.preventDefault(); controls[0].focus(); }
        },
    },
    mounted() {
        document.addEventListener('keydown', this.navigateDashboard);
        window.goofySetTheme = this.applyThemeChoice;
    },
    beforeUnmount() {
        document.removeEventListener('keydown', this.navigateDashboard);
        delete window.goofySetTheme;
    },
};
