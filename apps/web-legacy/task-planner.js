const TaskStepDraft = {
    props: { task: Object, api: Function },
    emits: ['saved', 'assistant'],
    data() { return { text: '', rows: [], error: '', busy: false, requestId: null, requestBody: null, notice: '' }; },
    computed: { selected() { return this.rows.filter(row => row.selected).map(row => row.title.trim()); } },
    methods: {
        review() {
            this.error = this.notice = '';
            try {
                const input = this.text.trim();
                const lines = input.startsWith('{') ? JSON.parse(input).steps :
                    input.split(/\r?\n/).map(line => line.trim().replace(/^(?:[-*•]|\d+[.)])\s+/, '')).filter(Boolean);
                if (!Array.isArray(lines) || lines.some(line => typeof line !== 'string' || !line.trim()
                    || line.trim().length > 180 || /[\r\n]/.test(line)) || !lines.length || lines.length > 20)
                    throw new Error('Review up to 20 steps, each on one line of up to 180 characters.');
                this.rows = lines.map(title => ({ selected: true, title: title.trim() }));
                this.requestBody = null;
                this.$nextTick(() => this.$refs.firstStep?.[0]?.focus());
            } catch (error) { this.error = error instanceof SyntaxError ? 'Paste one step per line or a valid JSON draft.' : error.message; }
        },
        async save() {
            if (this.busy || !this.selected.length) return;
            if (this.selected.some(s => !s || s.length > 180)) { this.error = 'Give each selected step a title.'; return; }
            this.error = '';
            this.busy = true;
            const body = JSON.stringify(this.selected);
            try {
                if (body !== this.requestBody) {
                    this.requestId = crypto.randomUUID();
                    this.requestBody = body;
                }
                const result = await this.api('/api/tasks/' + this.task.id + '/steps', 'POST',
                    { steps: this.selected, request_id: this.requestId }, { showAlert: false });
                this.rows = []; this.text = '';
                this.notice = result.added + (result.added === 1 ? ' step added.' : ' steps added.');
                if (result.existing) this.notice += ' ' + result.existing + ' already present.';
                this.$emit('saved');
            } catch (error) { this.error = error.message; }
            finally { this.busy = false; }
        }
    },
    template: `<details class="tp-draft"><summary>Draft steps</summary>
        <template v-if="!rows.length"><button v-if="!task.completed" type="button" @click="$emit('assistant', {event: $event, context: {task}})">Suggest steps with AI</button>
            <label>One step per line
            <textarea v-model="text" rows="4" maxlength="8000" placeholder="List or paste the steps you want to review"></textarea></label>
            <button type="button" :disabled="!text.trim()" @click="review">Review steps</button></template>
        <template v-else><p>Choose and edit the steps to add to “{{ task.title }}”.</p>
            <p v-if="task.completed">Adding unfinished steps will reopen this task.</p>
            <ul><li v-for="(row,i) in rows" :key="i"><input type="checkbox" v-model="row.selected" :disabled="busy" :aria-label="'Include step '+(i+1)">
                <input ref="firstStep" v-model="row.title" maxlength="180" :disabled="busy || !row.selected" :aria-label="'Step '+(i+1)"></li></ul>
            <div class="tp-actions"><button type="button" :disabled="busy || !selected.length" @click="save">Add selected steps ({{ selected.length }})</button>
                <button type="button" :disabled="busy" @click="rows=[];error=''">Back to draft</button></div></template>
        <p v-if="error" class="tp-error" role="alert">{{ error }}</p><p v-if="notice" class="tp-notice" role="status">{{ notice }}</p>
    </details>`
};

window.TaskPlanner = {
    components: { StepDraft: TaskStepDraft },
    props: {
        tasks: { type: Array, default: null },
        api: { type: Function, required: true }
    },
    emits: ['changed', 'detail', 'assistant'],
    data() {
        return {
            tabs: ['Today', 'Inbox', 'Upcoming', 'History'],
            weekdays: ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
            tab: 'Today', title: '', items: [], today: '', available: '', busy: false,
            notice: '', error: '', editing: null, draft: null, history: [], moreHistory: false, moveDay: '',
            goalFilter: '', requestNumber: 0
        };
    },
    computed: {
        goalOptions() {
            return [...new Set(this.regular.map(task => task.goal).filter(Boolean))].sort();
        },
        regular() {
            if (!this.tasks) return this.items;
            const regularIds = new Set(this.tasks.map(task => task.id));
            return this.items.filter(task => regularIds.has(task.id));
        },
        visible() {
            return this.regular.filter(task => {
                if (this.goalFilter && task.goal !== this.goalFilter) return false;
                const { day, status } = task.occurrence;
                if (this.tab === 'History') return task.has_history;
                if (this.tab === 'Upcoming' && task.schedule_paused) return true;
                if (status !== 'open' || task.schedule_paused) return false;
                if (this.available && (!task.duration_minutes || task.duration_minutes > this.available)) return false;
                if (this.tab === 'Inbox') return !day && !task.race_points;
                return this.tab === 'Today' ? (day ? day <= this.today : task.race_points > 0) : day > this.today;
            }).sort((a, b) => (a.occurrence.day || '').localeCompare(b.occurrence.day || '')
                || (a.deadline || '9999').localeCompare(b.deadline || '9999') || a.id - b.id);
        },
        selected() { return this.items.find(item => item.id === this.editing); }
    },
    mounted() {
        this.load();
        window.addEventListener('focus', this.load);
        this.focusCapture();
    },
    beforeUnmount() { window.removeEventListener('focus', this.load); },
    watch: {
        tasks() { this.load(); }
    },
    methods: {
        focusCapture() { this.$nextTick(() => this.$refs.capture?.focus()); },
        call(path, method = 'GET', data = null) {
            return this.api(path, method, data, { showAlert: false });
        },
        async load() {
            const request = ++this.requestNumber;
            try {
                const data = await this.call('/api/planner');
                if (request !== this.requestNumber) return;
                this.today = data.today;
                this.items = data.items;
            } catch (error) { if (request === this.requestNumber) this.error = error.message; }
        },
        async mutate(action) {
            if (this.busy) return;
            this.error = this.notice = '';
            this.busy = true;
            try {
                await action();
                await this.load();
                this.$emit('changed');
            } catch (error) {
                this.error = error.message;
                await this.load();
            } finally { this.busy = false; }
        },
        capture() {
            const title = this.title.trim();
            if (!title) return;
            return this.mutate(async () => {
                await this.call('/api/tasks', 'POST', { title });
                this.title = ''; this.editing = null; this.tab = 'Inbox'; this.available = ''; this.goalFilter = '';
                this.notice = 'Added to Inbox.';
                this.focusCapture();
            });
        },
        async edit(task) {
            this.editing = task.id;
            this.draft = { title: task.title, goal: task.goal || '', source_url: task.source_url || '',
                planned_day: task.planned_day || '', deadline: task.deadline || '', duration_minutes: task.duration_minutes,
                race_points: task.race_points, repeat_interval: task.repeat_interval || '',
                weekly_quota: task.weekly_quota || 3, schedule_days: [...task.schedule_days] };
            this.moveDay = task.occurrence.day || this.today;
            this.history = [];
            this.moreHistory = false;
            this.error = this.notice = '';
            this.$nextTick(() => this.$refs.editTitle?.focus());
            await this.loadHistory(task.id);
        },
        async loadHistory(id) {
            this.moreHistory = false;
            try {
                const rows = await this.call('/api/planner/' + id + '/history?offset=' + this.history.length);
                if (this.editing !== id) return;
                this.history = this.history.concat(rows);
                this.moreHistory = rows.length === 100;
            } catch (error) { this.error = error.message; this.moreHistory = true; }
        },
        save() {
            return this.mutate(async () => {
                const data = { ...this.draft, title: this.draft.title.trim(),
                    repeat_interval: this.draft.repeat_interval || null,
                    weekly_quota: this.draft.repeat_interval === 'quota' ? Number(this.draft.weekly_quota) : null,
                    schedule_days: this.draft.repeat_interval === 'weekdays' ? this.draft.schedule_days : [],
                    duration_minutes: this.draft.duration_minutes ? Number(this.draft.duration_minutes) : null,
                    race_points: Number(this.draft.race_points) };
                await this.call('/api/tasks/' + this.editing, 'PUT', data);
                this.leaveEditor(); this.notice = 'Plan saved.';
            });
        },
        leaveEditor() { this.editing = null; this.draft = null; this.focusCapture(); },
        changeTab(tab) { this.editing = null; this.error = this.notice = ''; this.tab = tab; },
        complete(task, state) {
            return this.mutate(async () => {
                await this.call('/api/tasks/' + task.id, 'PUT', { completed: state, progress: state ? 100 : 0,
                    include_subtasks: true, expected_occurrence: task.occurrence.key });
                this.leaveEditor(); this.notice = state ? 'Completed. You can undo this in History.' : 'Completion undone.';
            });
        },
        reschedule(task, action, key = task.occurrence.key) {
            return this.mutate(async () => {
                await this.call('/api/planner/' + task.id + '/occurrence', 'PUT', { key, action, day: this.moveDay });
                this.leaveEditor();
                this.notice = { move: 'Occurrence moved.', skip: 'Occurrence skipped.', restore: 'Occurrence restored.',
                    extra: 'Extra check-in saved to history.', 'undo-extra': 'Extra check-in undone.' }[action];
            });
        },
        pause(task) {
            return this.mutate(async () => {
                await this.call('/api/tasks/' + task.id, 'PUT', { schedule_paused: !task.schedule_paused });
                this.leaveEditor(); this.notice = task.schedule_paused ? 'Schedule resumed.' : 'Schedule paused.';
            });
        },
        openSteps(task) {
            const original = this.tasks?.find(row => row.id === task.id);
            if (original) this.$emit('detail', original);
        },
        recurrence(task) {
            if (task.repeat_interval === 'weekdays') return task.schedule_days.map(d => this.weekdays[d]).join(', ');
            if (task.repeat_interval === 'quota') return (task.week_count || 0) + ' of ' + task.weekly_quota + ' this week';
            return { daily: 'Daily', weekly: 'Weekly' }[task.repeat_interval];
        }
    },
    template: `
    <div class="task-planner">
        <template v-if="!selected || !draft">
            <form class="tp-capture" @submit.prevent="capture">
                <input ref="capture" v-model="title" type="text" aria-label="New mission title" placeholder="New mission…" required maxlength="500">
                <button :disabled="busy || !title.trim()">Add mission</button>
                <button type="button" :disabled="busy" @click="$emit('assistant', {event: $event, context: {mode: 'create', prompt: title}})">Draft with AI</button>
            </form>
            <nav class="tp-tabs" aria-label="Task lists"><button type="button" v-for="name in tabs" :key="name"
                :aria-pressed="tab===name" @click="changeTab(name)">{{ name }}</button></nav>
            <div class="tp-filters" v-if="regular.length">
                <label v-if="goalOptions.length">Goal <select v-model="goalFilter"><option value="">All goals</option>
                    <option v-for="name in goalOptions" :key="name">{{ name }}</option></select></label>
                <label v-if="tab!=='History'">Time available <select v-model.number="available"><option value="">Any duration</option>
                    <option :value="10">10 min</option><option :value="30">30 min</option><option :value="60">60 min</option></select></label>
            </div>
            <p v-if="!visible.length" class="tp-empty">{{ {Today:'Nothing planned for today.',Inbox:'Your inbox is empty.',Upcoming:'No upcoming or paused tasks.',History:'Completed, moved, and skipped occurrences appear here.'}[tab] }}</p>
            <ul class="tp-list"><li v-for="task in visible" :key="task.id">
                <div><button class="tp-title" @click="edit(task)">{{ task.title }}</button>
                    <div class="tp-meta"><span v-if="task.goal">{{ task.goal }}</span><span v-if="task.schedule_paused">Paused</span>
                    <span v-if="task.occurrence.day">{{ task.occurrence.day }}</span><span v-if="task.deadline">Due {{ task.deadline }}</span>
                    <span v-if="recurrence(task)">{{ recurrence(task) }}</span><span v-if="task.duration_minutes">{{ task.duration_minutes }} min</span>
                    <span v-if="task.race_points">+{{ task.race_points }} race</span></div>
                </div>
                <div class="tp-actions"><a v-if="task.source_url" :href="task.source_url" target="_blank" rel="noopener noreferrer">Open source ↗</a>
                    <button v-if="!task.schedule_paused && task.occurrence.status==='open' && (!task.occurrence.day || task.occurrence.day<=today) && tab!=='History'"
                        :disabled="busy" @click="complete(task,true)">Complete</button>
                    <button v-if="tab==='History' && task.completed" :disabled="busy" @click="complete(task,false)">Undo</button>
                    <button @click="edit(task)">{{ tab==='History' ? 'View' : 'Plan' }}</button></div>
            </li></ul>
        </template>
        <template v-else>
            <button type="button" class="tp-back" @click="leaveEditor">← {{ tab }}</button>
            <form class="tp-editor" @submit.prevent="save">
                <label class="tp-wide">Task<input ref="editTitle" v-model="draft.title" required maxlength="500"></label>
                <label>Goal<input v-model="draft.goal" list="tp-goals" maxlength="180" placeholder="e.g. Submit portfolio"></label>
                <datalist id="tp-goals"><option v-for="name in goalOptions" :value="name"></option></datalist>
                <label>Race points<input v-model.number="draft.race_points" type="number" min="0" max="10" required aria-describedby="tp-points"></label>
                <span id="tp-points" class="tp-help tp-wide">Choose 1–10 points to include this action in your race, or 0 to keep it out.</span>
                <label>{{ draft.repeat_interval ? 'Schedule starts' : 'Planned day' }}<input v-model="draft.planned_day" type="date"></label>
                <label>Deadline<input v-model="draft.deadline" type="date"></label>
                <label>Repeat<select v-model="draft.repeat_interval"><option value="">Once</option><option value="daily">Daily</option>
                    <option value="weekly">Weekly</option><option value="weekdays">Selected weekdays</option><option value="quota">Times per week</option></select></label>
                <label>Duration in minutes<input v-model.number="draft.duration_minutes" type="number" min="1" max="1440"></label>
                <fieldset v-if="draft.repeat_interval==='weekdays'" class="tp-wide tp-days"><legend>Scheduled weekdays</legend>
                    <label v-for="(day,i) in weekdays"><input type="checkbox" v-model="draft.schedule_days" :value="i">{{ day }}</label></fieldset>
                <label v-if="draft.repeat_interval==='quota'">Times per week<input type="number" v-model.number="draft.weekly_quota" min="1" max="7" required></label>
                <label class="tp-wide">Source link<input v-model="draft.source_url" type="url" maxlength="2048" placeholder="https://"></label>
                <div class="tp-actions tp-wide"><button :disabled="busy">Save plan</button>
                    <button v-if="tasks" type="button" @click="openSteps(selected)">Task details &amp; steps</button></div>
            </form>
            <step-draft :task="selected" :key="selected.id" :api="api" @saved="$emit('changed')" @assistant="$emit('assistant', $event)"></step-draft>
            <div class="tp-manage">
                <template v-if="!selected.schedule_paused && selected.occurrence.status==='open'">
                    <label>Move this occurrence<input v-model="moveDay" type="date" :min="today"></label>
                    <button :disabled="busy || !moveDay" @click="reschedule(selected,'move')">Move</button>
                    <button :disabled="busy" @click="reschedule(selected,'skip')">Skip occurrence</button>
                </template>
                <button v-if="selected.repeat_interval" :disabled="busy" @click="pause(selected)">{{ selected.schedule_paused?'Resume schedule':'Pause schedule' }}</button>
                <button v-if="selected.can_log_extra" :disabled="busy" @click="reschedule(selected,'extra','extra:'+today)">Log an extra check-in · 0 race points</button>
            </div>
            <details v-if="history.length" :open="tab==='History'" class="tp-history"><summary>Occurrence history</summary>
                <ul><li v-for="row in history" :key="row.key">
                    <span>{{ (row.completed_at || row.day || '').slice(0,10) }} · {{ row.status }}</span>
                    <button v-if="row.status==='skipped' && (row.key==='once' || row.day>=today)" :disabled="busy" @click="reschedule(selected,'restore',row.key)">Restore</button>
                    <button v-if="row.status==='extra' && row.day===today" :disabled="busy" @click="reschedule(selected,'undo-extra',row.key)">Undo extra check-in</button>
                </li></ul><button v-if="moreHistory" type="button" @click="loadHistory(selected.id)">Load older occurrences</button></details>
        </template>
        <p v-if="error" class="tp-error" role="alert">{{ error }}</p>
        <p class="tp-notice" role="status">{{ notice }}</p>
    </div>`
};
