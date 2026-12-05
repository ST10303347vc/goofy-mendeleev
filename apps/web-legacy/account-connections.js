window.AccountConnections = {
    components: { SetVoiceEntry: window.SetVoiceEntry },
    props: { request: Function, review: Function },
    emits: ['slots', 'clear'],
    data() {
        return { providers: null, busy: false, error: '', project: '', projects: [], timer: null, disposed: false };
    },
    mounted() { this.run(this.load); },
    beforeUnmount() { this.disposed = true; clearTimeout(this.timer); },
    methods: {
        async run(operation) {
            if (this.busy) return;
            this.busy = true;
            this.error = '';
            try { await operation(); } catch (error) { this.error = error.message; }
            finally { this.busy = false; }
        },
        async load() {
            const data = await this.request('/api/accounts');
            if (this.disposed) return;
            this.providers = data;
            this.project ||= data.todoist.project || '';
            clearTimeout(this.timer);
            if (Object.values(data).some(p => p.pending)) {
                this.timer = setTimeout(() => this.run(this.load), 1500);
            }
        },
        async manage(name, action) {
            await this.run(async () => {
                const result = await this.request('/api/accounts/' + name + '/' + action, 'POST', {project: this.project});
                if (action === 'projects') {
                    this.projects = result.projects;
                    if (!this.projects.some(p => p.id === this.project)) this.project = '';
                }
                if (action === 'sync' && name === 'todoist') await this.review(result);
                if (action === 'sync' && name === 'google') this.$emit('slots', result.slots);
                if (action === 'disconnect') {
                    if (name === 'todoist') { this.project = ''; this.projects = []; }
                    this.$emit('clear', name);
                }
                await this.load();
            });
        },
    },
    template: `
      <div class="workspace-fields">
        <div v-for="(state,name) in providers" :key="name" class="workspace-fields">
          <strong>{{ name === 'todoist' ? 'Todoist' : 'Google Calendar' }}</strong>
          <p>{{ name === 'todoist' ? 'Read completions from a selected project and match them to today’s tasks.' :
            'Find open time on your primary calendar using availability only.' }}</p>
          <p v-if="state.error" role="alert">{{ state.error }}</p>
          <p v-if="state.pending" role="status">Complete sign-in in your browser.</p>
          <p v-else-if="!state.configured && !state.error">Desktop OAuth setup required.</p>
          <button v-if="state.configured && !state.pending" type="button" :disabled="busy"
            @click="manage(name,'connect')">{{ state.connected ? 'Reconnect' : 'Connect account' }}</button>
          <template v-if="state.connected && state.configured">
            <button v-if="name === 'todoist'" type="button" :disabled="busy" @click="manage(name,'projects')">Load projects</button>
            <label v-if="name === 'todoist' && projects.length">Todoist project
              <select v-model="project"><option value="">Choose a project</option>
              <option v-for="p in projects" :value="p.id" :key="p.id">{{p.name}}</option></select>
            </label>
            <button type="button" :disabled="busy || (name === 'todoist' && !project)" @click="manage(name,'sync')">
              {{ name === 'todoist' ? 'Review today’s completions' : 'Find open time' }}
            </button>
            <small v-if="state.last_sync">Last synced {{ new Date(state.last_sync).toLocaleString() }}</small>
          </template>
          <button v-if="state.connected || state.pending" :disabled="busy" type="button"
            @click="manage(name,'disconnect')">{{ state.pending ? 'Cancel sign-in and disconnect' : 'Disconnect on this device' }}</button>
        </div>
        <p v-if="error" role="alert">{{error}}</p>
        <set-voice-entry key-only></set-voice-entry>
      </div>`,
};
