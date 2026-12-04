(() => {
    const providers = { deepseek: 'DeepSeek Flash', claude: 'Claude Haiku 5.5' };
    const examples = ['Add renew my passport', 'Move Renew my passport to priority', 'I ran 4.2 km in 25:30'];
    const maxImageSize = 4 * 1024 * 1024;
    const loadLabels = {dumbbell_per_hand: 'kg per hand', barbell_total: 'kg total',
        single_implement: 'kg per implement', bodyweight: 'kg added'};

    function preferredProvider() {
        try {
            const key = localStorage.getItem('goofy-assistant-provider');
            if (Object.hasOwn(providers, key)) return key;
        } catch {}
        return 'deepseek';
    }

    function durationText(seconds) {
        if (!seconds) return '';
        return Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0');
    }

    function secondsFrom(text) {
        if (!text.trim()) return null;
        const match = /^([0-9]{1,4}):([0-5][0-9])$/.exec(text.trim());
        const seconds = match ? Number(match[1]) * 60 + Number(match[2]) : 0;
        if (seconds < 1 || seconds > 86400) throw new Error('Enter duration as minutes and seconds, such as 25:30.');
        return seconds;
    }

    window.GoofyAssistant = {
        props: ['context', 'exercises'],
        emits: ['close', 'changed', 'locked'],
        data() {
            return {
                providers, examples, loadLabels, selected: preferredProvider(), known: null, key: '', showKey: false,
                prompt: this.context?.prompt || '', file: null, imageUrl: '', dragging: false, draft: null,
                draftId: null, duration: '', busy: false, error: '', note: '',
            };
        },
        computed: {
            mode() { return this.context?.task ? 'steps' : this.context?.mode || 'any'; },
            providerLabel() { return providers[this.selected]; },
            configured() { return !!this.known?.[this.selected]?.configured; },
            canSend() { return this.configured && !!(this.prompt.trim() || this.file || this.mode === 'steps'); },
            actionLabel() {
                return {create_task: 'Add task', append_steps: 'Add steps', priority: 'Move to Priority',
                    log_workout: 'Log activity'}[this.draft?.action];
            },
        },
        mounted() {
            this.$refs.prompt.focus();
            this.loadProviders();
        },
        beforeUnmount() { this.clearImage(); },
        methods: {
            async call(path, method = 'GET', body = null) {
                const headers = {'X-Goofy-Assistant': '1'};
                if (body && !(body instanceof FormData)) {
                    headers['Content-Type'] = 'application/json';
                    body = JSON.stringify(body);
                }
                const response = await fetch('/api/assistant/' + path, {method, headers, body, cache: 'no-store'});
                if (response.status === 423) this.$emit('locked');
                if (!response.ok) {
                    const result = await response.json().catch(() => ({}));
                    throw new Error(result.error || (response.status === 413 ? 'Choose a smaller image.' : 'Could not finish this request.'));
                }
                return response.json();
            },
            async loadProviders() {
                try { this.known = (await this.call('providers')).providers; }
                catch (error) { this.error = error.message; }
            },
            changeProvider() {
                try { localStorage.setItem('goofy-assistant-provider', this.selected); } catch {}
                this.key = this.error = this.note = '';
                this.showKey = false;
            },
            async saveKey(remove = false) {
                if (this.busy) return;
                this.busy = true;
                this.error = this.note = '';
                const key = this.key.trim();
                this.key = '';
                try {
                    this.known = (await this.call('providers', remove ? 'DELETE' : 'PUT', {provider: this.selected, key})).providers;
                    this.showKey = false;
                    this.note = remove ? 'API key removed.' : 'API key saved on this device.';
                } catch (error) { this.error = error.message; }
                finally { this.busy = false; }
            },
            clearImage() {
                if (this.imageUrl) URL.revokeObjectURL(this.imageUrl);
                this.imageUrl = '';
                this.file = null;
            },
            attach(file) {
                if (!file || this.mode !== 'any' || this.busy || this.draft) return;
                if (!['image/png', 'image/jpeg'].includes(file.type) || file.size > maxImageSize) {
                this.error = 'Choose a PNG or JPEG up to 4 MB.';
                    return;
                }
                this.clearImage();
                this.file = file;
                this.imageUrl = URL.createObjectURL(file);
                this.error = this.note = '';
            },
            drop(event) {
                this.dragging = false;
                this.attach(event.dataTransfer.files[0]);
            },
            paste(event) {
                const picture = [...(event.clipboardData?.files || [])].find(file => file.type.startsWith('image/'));
                if (picture) { event.preventDefault(); this.attach(picture); }
            },
            async preview() {
                if (this.busy || !this.canSend) return;
                this.busy = true;
                this.error = this.note = '';
                const form = new FormData();
                form.append('provider', this.selected);
                form.append('prompt', this.prompt.trim());
                form.append('mode', this.mode);
                if (this.context?.task) form.append('task_id', this.context.task.id);
                if (this.file) form.append('image', this.file, 'workout-image');
                try {
                    const result = await this.call('preview', 'POST', form);
                    if (!result.draft) { this.note = result.message; return; }
                    this.draft = result.draft;
                    this.draftId = result.id;
                    this.duration = durationText(this.draft.tracking?.duration_seconds);
                    this.$nextTick(() => this.$refs.review?.focus());
                } catch (error) { this.error = error.message; }
                finally { this.busy = false; }
            },
            back() {
                this.draft = this.draftId = null;
                this.error = '';
                this.$nextTick(() => this.$refs.prompt?.focus());
            },
            exerciseTitle(id) { return this.exercises?.find(item => item.id === id)?.title || id; },
            async apply() {
                if (this.busy || !this.draft) return;
                this.busy = true;
                this.error = this.note = '';
                try {
                    const {action, title, steps, priority, day, tracking} = this.draft;
                    const edits = {};
                    if (action === 'create_task') Object.assign(edits, {title, priority});
                    if (steps) edits.steps = steps.map(step => step.trim()).filter(Boolean);
                    if (action === 'log_workout') {
                        const seconds = secondsFrom(this.duration);
                        edits.day = day;
                        edits.tracking = {...tracking, duration_seconds: seconds, distance_km: tracking.distance_km || null};
                        if (tracking.sets) {
                            edits.tracking.sets = tracking.sets.map(set => ({
                                ...set, reps: set.reps || null, seconds: set.seconds || null,
                                load_kg: set.load_kg === '' ? null : set.load_kg,
                            }));
                        }
                    }
                    const result = await this.call('apply', 'POST', {id: this.draftId, edits});
                    this.draft = this.draftId = null;
                    this.prompt = '';
                    this.clearImage();
                    this.note = result.message;
                    this.$emit('changed');
                    this.$nextTick(() => this.$refs.prompt?.focus());
                } catch (error) { this.error = error.message; }
                finally { this.busy = false; }
            },
        },
        template: `
          <div class="assistant-overlay" @click.self="!busy && $emit('close')">
              <section class="assistant-panel" role="dialog" aria-modal="true" aria-labelledby="assistant-title"
                     @keydown.esc="busy && $event.preventDefault()"
                     @dragover.prevent="dragging = true" @dragleave.self="dragging = false" @drop.prevent="drop" @paste="paste">
              <header class="assistant-header">
                <h2 id="assistant-title">Assistant</h2>
                <button type="button" class="assistant-close" aria-label="Close Assistant" :disabled="busy" @click="$emit('close')">×</button>
              </header>
              <template v-if="!draft">
                <div class="assistant-provider">
                  <label>Provider <select v-model="selected" @change="changeProvider" :disabled="busy">
                    <option v-for="(label, name) in providers" :key="name" :value="name">{{ label }}</option>
                  </select></label>
                  <button type="button" v-if="configured" @click="showKey=!showKey" :disabled="busy">{{ showKey ? 'Hide key' : 'Manage key' }}</button>
                </div>
                <form v-if="known && (!configured || showKey)" class="assistant-key" @submit.prevent="saveKey()">
                  <label>{{ providerLabel }} API key <input type="password" v-model="key" autocomplete="off" spellcheck="false" maxlength="257"></label>
                  <small v-if="selected === 'deepseek'">This key also powers voice entry in guided workouts.</small>
                  <div class="assistant-actions">
                    <button type="submit" :disabled="busy || !key.trim()">Save key</button>
                    <button v-if="configured" type="button" :disabled="busy" @click="saveKey(true)">Remove key</button>
                  </div>
                </form>
                <form class="assistant-form" @submit.prevent="preview">
                  <label>{{ context?.task ? 'Steps for ' + context.task.title : mode === 'create' ? 'New task' : 'What should the app do?' }}
                    <textarea ref="prompt" v-model="prompt" rows="3" maxlength="1500" :disabled="busy"
                      :placeholder="context?.task ? 'Add optional details' : 'I ran 4.2 km in 25:30'"></textarea>
                  </label>
                  <div v-if="mode === 'any'" class="assistant-media" :class="{ dragging }">
                    <img v-if="imageUrl" :src="imageUrl" alt="Attached workout image">
                    <button v-if="imageUrl" type="button" @click="clearImage" :disabled="busy">Remove image</button>
                    <label v-else>Attach a workout image <input type="file" accept="image/png,image/jpeg" :disabled="busy"
                        @change="attach($event.target.files[0]); $event.target.value=''"></label>
                    <small v-if="!imageUrl">Drop or paste a PNG or JPEG here.</small>
                  </div>
                  <div v-if="mode === 'any' && !prompt && !file && !busy" class="assistant-examples">
                    <button v-for="sample in examples" :key="sample" type="button" @click="prompt=sample; $refs.prompt.focus()">{{ sample }}</button>
                  </div>
                  <div class="assistant-actions"><button type="submit" class="assistant-primary" :disabled="busy || !canSend">
                    {{ busy ? 'Working…' : 'Send to ' + providerLabel }}</button></div>
                </form>
              </template>
              <form v-else class="assistant-form" @submit.prevent="apply">
                <h3 ref="review" tabindex="-1">{{ actionLabel }}</h3>
                <label v-if="draft.action === 'create_task'">Task title <input v-model="draft.title" required maxlength="500" :disabled="busy"></label>
                <p v-else>{{ draft.title }}</p>
                <label v-if="draft.action === 'create_task'" class="assistant-check"><input type="checkbox" v-model="draft.priority" :disabled="busy"> Place in Priority</label>
                  <ol v-if="draft.steps?.length" class="assistant-steps" aria-label="Suggested subtasks">
                  <li v-for="(step,index) in draft.steps" :key="index">
                    <input v-model="draft.steps[index]" :aria-label="'Step ' + (index + 1)" maxlength="180" :disabled="busy">
                    <button type="button" :aria-label="'Remove step ' + (index + 1)" @click="draft.steps.splice(index, 1)" :disabled="busy">×</button>
                  </li>
                </ol>
                <div v-if="draft.action === 'log_workout'" class="assistant-measures">
                  <label>Date <input type="date" v-model="draft.day" required :disabled="busy"></label>
                  <label>Duration (min:sec) <input v-model="duration" placeholder="25:30" :disabled="busy"></label>
                  <label>Distance (km) <input type="number" min="0.001" max="1000" step="any" v-model.number="draft.tracking.distance_km" :disabled="busy"></label>
                  <label class="assistant-wide">Notes <input v-model="draft.tracking.quality_note" maxlength="500" :disabled="busy"></label>
                  <ul class="assistant-wide" v-if="draft.tracking.sets?.length" aria-label="Recorded sets">
                    <li class="assistant-set" v-for="(set,index) in draft.tracking.sets" :key="index">
                      <strong>{{ exerciseTitle(set.exercise_id) }} · {{ set.set_class }}</strong>
                      <label>Reps <input type="number" min="1" max="9999" v-model.number="set.reps" :disabled="busy"></label>
                      <label>Seconds <input type="number" min="1" max="3600" v-model.number="set.seconds" :disabled="busy"></label>
                      <label v-if="set.load_kg != null">{{ loadLabels[set.load_convention] || 'kg' }} <input type="number" min="0" :max="set.load_convention === 'bodyweight' ? 0 : 1000" step="any" v-model.number="set.load_kg" :disabled="busy"></label>
                      <button type="button" :disabled="busy" @click="draft.tracking.sets.splice(index,1)" :aria-label="'Remove set ' + (index + 1)">×</button>
                    </li>
                  </ul>
                </div>
                <div class="assistant-actions">
                  <button type="submit" class="assistant-primary" :disabled="busy || (draft.action === 'append_steps' && !draft.steps.some(step=>step.trim()))">{{ busy ? 'Saving…' : actionLabel }}</button>
                  <button type="button" :disabled="busy" @click="back">Back to request</button>
                </div>
              </form>
              <p v-if="error" class="assistant-error" role="alert">{{ error }}</p>
              <p v-if="note" class="assistant-note" role="status">{{ note }}</p>
            </section>
          </div>`,
    };
})();
