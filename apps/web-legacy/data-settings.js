window.DataSettings = {
    components: { AccountConnections: window.AccountConnections },
    props: { authMode: { type: String, default: 'local' } },
    emits: ['changed', 'signed-out'],
    data() {
        return { info: null, pending: false, message: '', error: '', diagnostics: '', restoreName: '', restoreFile: null,
            restoreReady: false, completions: [], choices: [], today: '', slots: null, project: '', connectionsOpen: false,
            confirmForget: false };
    },
    computed: {
        projects() { return [...new Set(this.completions.map(item => item.project).filter(Boolean))]; },
        visibleCompletions() { return this.completions.filter(item => !this.project || item.project === this.project); }
    },
    mounted() { this.run(async () => { await this.load(); }); },
    methods: {
        async request(url, method = 'GET', payload) {
            const options = { method };
            if (payload !== undefined) {
                options.headers = { 'Content-Type': 'application/json' };
                options.body = JSON.stringify(payload);
            }
            const response = await fetch(url, options);
            const data = await response.json().catch(() => ({}));
            if (!response.ok) throw new Error(data.error || 'The request failed. Reopen Settings and try again.');
            return data;
        },
        async run(action) {
            if (this.pending) return;
            this.pending = true;
            this.error = this.message = '';
            try { await action(); } catch (error) { this.error = error.message; }
            finally { this.pending = false; }
        },
        async load() { this.info = await this.request('/api/workspace'); },
        createDiagnostics() {
            this.run(async () => {
                const report = await this.request('/api/workspace/diagnostics');
                const system = (report.system === 'darwin' || report.system === 'Darwin') ? 'macOS' : report.system;
                this.diagnostics = [
                    'App version  ' + report.version,
                    'Operating system  ' + system,
                    'Database engine  ' + (report.database || report.sqlite),
                    'Database integrity  ' + report.integrity,
                ].join('\n');
            });
        },
        async copyDiagnostics() {
            try {
                await navigator.clipboard.writeText(this.diagnostics);
                this.message = 'Diagnostic summary copied.';
            } catch {
                this.$refs.report.focus();
                this.$refs.report.select();
                this.message = 'Summary selected. Use your copy shortcut.';
            }
        },
        togglePlan(enabled) {
            this.run(async () => {
                await this.request('/api/workspace/example-plan', 'PUT', { enabled });
                await this.load();
                this.$emit('changed');
            });
        },
        backup() {
            this.run(async () => {
                const result = await this.request('/api/workspace/backups', 'POST', {});
                await this.load();
                this.restoreName = result.name;
                this.restoreFile = null;
                this.restoreReady = false;
                this.message = 'Backup saved to ' + result.path;
            });
        },
        chooseBackup(event) {
            this.restoreFile = event.target.files[0] || null;
            this.restoreName = '';
            this.restoreReady = false;
        },
        async readFile(file, limit) {
            if (!file || file.size > limit) throw new Error('Choose a file under ' + (limit / 1048576) + ' MB.');
            return file.text();
        },
        restore() {
            this.run(async () => {
                const payload = this.restoreFile ?
                    { backup: JSON.parse(await this.readFile(this.restoreFile, 120 * 1048576)) } : { name: this.restoreName };
                await this.request('/api/workspace/restore', 'POST', { ...payload, confirm: true });
                window.location.reload();
            });
        },
        todoist(event) {
            const file = event.target.files[0];
            event.target.value = '';
            if (!file) return;
            this.run(async () => {
                const contents = JSON.parse(await this.readFile(file, 3 * 1048576));
                await this.previewCompletions(contents);
            });
        },
        async previewCompletions(contents) {
            const data = await this.request('/api/imports/todoist/preview', 'POST', contents);
            const planner = await this.request('/api/planner');
            this.today = data.today;
            this.choices = planner.items.filter(task => task.occurrence?.key && !task.schedule_paused &&
                task.occurrence.status !== 'skipped' && (!task.occurrence.day || task.occurrence.day <= data.today));
            this.completions = data.items.map(item => ({ ...item, target: '' }));
            this.project = '';
            this.message = this.completions.length + ' completions available for review.';
        },
        clearAccountPreview(name) {
            if (name === 'todoist') { this.completions = []; this.project = ''; }
            else this.slots = null;
            this.message = '';
        },
        forgetLinks() {
            this.run(async () => {
                await this.request('/api/imports/todoist/forget', 'POST', {confirm: true});
                this.confirmForget = false;
                this.clearAccountPreview('todoist');
                await this.load();
                this.message = 'Removed Todoist source details from this workspace.';
            });
        },
        link(item) {
            this.run(async () => {
                const task = this.choices.find(choice => choice.id === item.target);
                if (!task) throw new Error('Choose a local task first.');
                await this.request('/api/imports/todoist/link', 'POST', { item, task_id: task.id, occurrence: task.occurrence.key });
                item.linked = true;
                await this.load();
                this.message = 'Linked to ' + task.title + '.';
                this.$emit('changed');
            });
        },
        calendar(event) {
            const file = event.target.files[0];
            event.target.value = '';
            if (!file) return;
            this.run(async () => {
                const calendar = await this.readFile(file, 3 * 1048576);
                this.slots = (await this.request('/api/imports/calendar', 'POST', { calendar })).slots;
            });
        },
        slotLabel(slot) {
            const start = new Date(slot.start), end = new Date(slot.end);
            return start.toLocaleDateString(undefined, { weekday: 'short', month: 'short', day: 'numeric' }) +
                ' · ' + start.toLocaleTimeString([], {hour:'2-digit',minute:'2-digit'}) + ' – ' +
                end.toLocaleTimeString([], {hour:'2-digit',minute:'2-digit'});
        },
        signOut() {
            this.run(async () => {
                await this.request('/api/auth/logout', 'POST', {});
                this.$emit('signed-out');
            });
        }
    },
    template: `
    <section class="workspace-settings">
      <details><summary>Data and privacy</summary><div v-if="info" class="workspace-fields">
        <p>Your tasks, health records, and race history are stored on this device.</p>
        <code>{{ info.data_path }}</code>
        <label><input type="checkbox" :checked="info.example_training_plan" :disabled="pending" @change="togglePlan($event.target.checked)"> Show the example training routine</label>
        <button type="button" :disabled="pending" @click="backup">Save readable JSON backup</button>
        <p>Backups include private records. Copy a file from this folder to keep a portable copy.</p><code>{{ info.backup_folder }}</code>
        <label v-if="info.backups.length">Saved backups
          <select v-model="restoreName" @change="restoreFile=null;restoreReady=false"><option value="">Choose a backup</option><option v-for="name in info.backups" :key="name">{{name}}</option></select>
        </label>
        <label>Or open a backup file <input type="file" accept=".json,application/json" @change="chooseBackup"></label>
        <button v-if="(restoreFile || restoreName) && !restoreReady" type="button" @click="restoreReady=true">Review restore</button>
        <div v-if="restoreReady"><p>Replace the current workspace with {{ restoreFile?.name || restoreName }}? A recovery copy of your current data will be saved first.</p>
          <button type="button" :disabled="pending" @click="restore">Replace and restore</button> <button type="button" @click="restoreReady=false">Cancel</button>
        </div>
        <button type="button" :disabled="pending" @click="createDiagnostics">Generate diagnostic summary</button>
        <p>The summary contains the app version, operating system family, SQLite version, and database integrity result.</p>
        <template v-if="diagnostics"><textarea ref="report" aria-label="Diagnostic summary" rows="4" readonly :value="diagnostics"></textarea>
          <button type="button" @click="copyDiagnostics">Copy summary</button></template>
      </div></details>
      <details @toggle="connectionsOpen=$event.target.open"><summary>Connections and imports</summary><div class="workspace-fields">
        <account-connections v-if="connectionsOpen" :request="request" :review="previewCompletions"
          @slots="slots=$event" @clear="clearAccountPreview"></account-connections>
        <div v-if="info?.import_count">
          <button v-if="!confirmForget" type="button" @click="confirmForget=true">Forget Todoist source details</button>
          <template v-else><p>Remove {{info.import_count}} saved source links? Completed tasks and earned distance stay in your history. A one-way fingerprint prevents duplicate credit. Older backups keep their original contents.</p>
          <button type="button" :disabled="pending" @click="forgetLinks">Remove source details</button>
          <button type="button" @click="confirmForget=false">Cancel</button></template>
        </div>
        <label>Find open time in a calendar file <input type="file" accept=".ics,text/calendar" @change="calendar" :disabled="pending"></label>
        <p>Open an .ics export to see gaps of 15 minutes or more between 09:00 and 17:00 over the next seven days. Event details stay in this preview.</p>
        <ul v-if="slots?.length" class="workspace-list"><li v-for="s in slots" :key="s.start">{{slotLabel(s)}}</li></ul>
        <p v-if="slots && !slots.length">No open blocks in this window.</p>
        <label>Review Todoist completions <input type="file" accept=".json,application/json" @change="todoist" :disabled="pending"></label>
        <p>Open a completed-tasks API JSON file. Choose a local task to credit for a completion from today.</p>
        <label v-if="projects.length">Project <select v-model="project"><option value="">All projects</option><option v-for="id in projects" :key="id">{{id}}</option></select></label>
        <ul v-if="visibleCompletions.length" class="workspace-list"><li v-for="item in visibleCompletions" :key="item.id + item.completed_at">
          <strong>{{item.content}}</strong> · {{item.day}}
          <span v-if="item.linked"> · Linked</span>
          <div v-else-if="item.day === today"><label>Local task <select v-model="item.target"><option value="">Select task</option><option v-for="task in choices" :value="task.id" :key="task.id">{{task.title}}</option></select></label>
          <button type="button" :disabled="!item.target || pending" @click="link(item)">Link completion</button></div>
        </li></ul>
      </div></details>
      <div v-if="authMode === 'cloud'" class="workspace-fields">
        <button type="button" :disabled="pending" @click="signOut">Sign out</button>
      </div>
      <p v-if="error" role="alert">{{error}}</p><p v-if="message" role="status">{{message}}</p>
    </section>`
};
