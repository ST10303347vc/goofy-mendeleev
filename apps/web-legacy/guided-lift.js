(() => {
    const dates = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', year: 'numeric', timeZone: 'UTC' });
    const conventions = {
        dumbbell_per_hand: 'per hand', barbell_total: 'barbell total',
        single_implement: 'single implement', bodyweight: 'bodyweight',
    };
    const classes = { working: 'Working', 'warm-up': 'Warm-up', practice: 'Practice', power: 'Power' };
    const numeric = ['load_kg', 'reps', 'seconds', 'rir'];
    const notes = ['assistance', 'variation', 'symptom_note'];
    const hasValue = value => value != null && value !== '';
    const formatDay = day => dates.format(new Date(day + 'T12:00:00Z'));
    const hasActual = input => [...numeric, ...notes].some(key => hasValue(input?.[key]));

    function setText(set) {
        const parts = [];
        if (set.load_kg != null) parts.push(set.load_kg + ' kg' + (conventions[set.load_convention] ? ' · ' + conventions[set.load_convention] : ''));
        else if (set.load_convention === 'bodyweight') parts.push('Bodyweight');
        if (set.reps != null) parts.push(set.reps + (set.reps === 1 ? ' rep' : ' reps'));
        if (set.seconds != null) parts.push(set.seconds + ' s hold');
        if (set.rir != null) parts.push(set.rir + ' RIR');
        if (set.assistance) parts.push(set.assistance);
        if (set.variation) parts.push(set.variation);
        return parts.join(' · ');
    }

    window.GuidedLift = {
        name: 'GuidedLift',
        components: { SetVoiceEntry: window.SetVoiceEntry },
        props: ['item', 'day', 'history', 'save'],
        emits: ['pause', 'finished', 'locked'],
        data() {
            return { block: this.item, draft: null, revision: 0, saved: '', pending: null,
                loading: true, finishing: false, error: '', message: '', conflict: false, voiceKey: 0, confirmDiscard: false };
        },
        computed: {
            path() { return '/api/health/guided-lift/' + encodeURIComponent(this.day) + '/' + encodeURIComponent(this.item.slot); },
            moves() { return this.block.prescription || []; },
            currentIndex() { return this.moves.findIndex(move => move.id === this.draft?.exercise_id); },
            current() { return this.moves[this.currentIndex]; },
            variants() { return this.current ? [this.current, ...(this.current.alternatives || [])] : []; },
            selectedExercise() { return this.variants.find(move => move.id === this.draft?.variants[this.current?.id]) || this.current; },
            input() {
                return { set_class: 'working', load_convention: this.selectedExercise?.load_convention || '',
                    ...this.draft?.inputs[this.selectedExercise?.id] };
            },
            sets() { return this.draft?.tracking.sets || []; },
            skipped() { return this.draft?.tracking.skipped_exercises || []; },
            classes() { return classes; },
            conventions() { return conventions; },
            unfinished() { return Object.keys(this.draft?.inputs || {}).filter(id => hasActual(this.draft.inputs[id])); },
            priorSets() {
                if (!this.selectedExercise) return [];
                const prior = [];
                for (const record of this.history || []) {
                    if (record.status !== 'completed' || record.day >= this.day) continue;
                    for (const set of (record.tracking?.sets || []).slice().reverse()) {
                        if (set.exercise_id === this.selectedExercise.id && set.set_class === 'working') {
                            prior.push({ ...set, day: record.day });
                        }
                    }
                }
                const last = this.selectedExercise.last_work;
                if (last && last.day < this.day && !prior.some(set => set.day === last.day)) prior.push(last);
                return prior;
            },
            comparable() {
                return this.priorSets.find(set => set.load_convention && set.load_convention === this.input.load_convention &&
                    (set.load_convention === 'bodyweight' || set.load_kg != null) &&
                    (this.selectedExercise.id !== 'assisted-pull-up' || !!set.assistance?.trim()) &&
                    (set.assistance || '').trim() === (this.input.assistance || '').trim() &&
                    (set.variation || '').trim() === (this.input.variation || '').trim());
            },
        },
        mounted() { this.load(); },
        methods: {
            formatDay, setText, hasActual,
            async request(method = 'GET', body = null) {
                const options = { method, cache: 'no-store' };
                if (body) Object.assign(options, { headers: { 'Content-Type': 'application/json' }, body: JSON.stringify(body) });
                const response = await fetch(this.path, options);
                const data = await response.json();
                if (!response.ok) {
                    if (response.status === 423) this.$emit('locked');
                    throw Object.assign(new Error(data.error || 'Could not save this lift.'), { status: response.status });
                }
                return data;
            },
            async load() {
                this.loading = true;
                this.error = '';
                try {
                    const result = await this.request();
                    this.block = result.block || this.item;
                    if (!this.moves.length) throw new Error('This lift has no prescribed exercises.');
                    this.revision = result.revision;
                    const initial = { exercise_id: this.moves[0].id, view: 'exercise', variants: {}, inputs: {},
                        tracking: { sets: [], skipped_exercises: [] } };
                    this.draft = { ...initial, ...result.draft, tracking: { ...initial.tracking, ...result.draft?.tracking } };
                    if (!this.current) this.draft.exercise_id = this.moves[0].id;
                    this.saved = result.draft ? JSON.stringify(this.draft) : '';
                    if (!result.draft) await this.flush();
                    this.$nextTick(() => this.$refs.title?.focus());
                } catch (error) { this.error = error.message; }
                finally { this.loading = false; }
            },
            flush() {
                if (this.pending) return this.pending;
                this.pending = this.writeChanges().finally(() => { this.pending = null; });
                return this.pending;
            },
            async writeChanges() {
                try {
                    let snapshot = JSON.stringify(this.draft);
                    while (snapshot !== this.saved) {
                        const result = await this.request('PUT', { revision: this.revision, draft: JSON.parse(snapshot) });
                        this.revision = result.revision;
                        this.saved = snapshot;
                        snapshot = JSON.stringify(this.draft);
                    }
                    this.error = '';
                    return true;
                } catch (error) {
                    if (error.status === 409) {
                        this.conflict = true;
                        this.error = 'This draft changed in another window. Reload the saved draft to continue.';
                    } else this.error = error.message;
                    return false;
                }
            },
            changed() {
                this.message = '';
                if (!this.conflict) this.flush();
            },
            async reload() {
                this.conflict = false;
                this.draft = null;
                await this.load();
            },
            selectMove(move) {
                this.draft.exercise_id = move.id;
                this.draft.view = 'exercise';
                this.changed();
                this.$nextTick(() => this.$refs.exerciseTitle?.focus());
            },
            next() {
                const move = this.moves[this.currentIndex + 1];
                if (move) this.selectMove(move);
                else this.review();
            },
            review() { this.draft.view = 'review'; this.changed(); this.$nextTick(() => this.$refs.reviewTitle?.focus()); },
            setVariant(id) { this.draft.variants[this.current.id] = id; this.changed(); },
            updateInput(fields) {
                this.draft.inputs[this.selectedExercise.id] = { ...this.input, ...fields };
                this.changed();
            },
            clearInput() { delete this.draft.inputs[this.selectedExercise.id]; this.voiceKey++; this.changed(); },
            applyVoiceSet(fields) { this.updateInput(fields); this.message = 'Voice fields applied. Review the set before recording.'; },
            rowsFor(move) {
                const ids = [move.id, ...(move.alternatives || []).map(option => option.id)];
                return this.sets.map((set, index) => ({ set, index })).filter(row => ids.includes(row.set.exercise_id));
            },
            labelFor(id) {
                for (const move of this.moves) {
                    const variant = [move, ...(move.alternatives || [])].find(option => option.id === id);
                    if (variant) return variant.title;
                }
                return id;
            },
            workingCount(move) { return this.rowsFor(move).filter(row => row.set.set_class === 'working').length; },
            recordSet() {
                const input = this.input;
                if (!hasValue(input.reps) && !hasValue(input.seconds)) { this.error = 'Enter the reps or hold seconds you completed.'; return; }
                if (this.sets.length >= 100) { this.error = 'This session contains 100 sets.'; return; }
                const set = { exercise_id: this.selectedExercise.id, set_class: input.set_class };
                if (input.load_convention) set.load_convention = input.load_convention;
                for (const key of numeric) if (hasValue(input[key])) set[key] = Number(input[key]);
                for (const key of notes) if (input[key]?.trim()) set[key] = input[key].trim();
                this.draft.tracking.sets.push(set);
                this.clearInput();
                this.message = 'Set recorded.';
            },
            removeSet(index) { this.draft.tracking.sets.splice(index, 1); this.changed(); },
            skipMove() {
                const id = this.current.id;
                if (this.skipped.includes(id)) this.draft.tracking.skipped_exercises = this.skipped.filter(key => key !== id);
                else {
                    this.draft.tracking.skipped_exercises.push(id);
                    this.next();
                }
                this.changed();
            },
            async pause() {
                if (this.finishing || this.loading) return;
                if (this.draft && !this.conflict && !(await this.flush())) return;
                this.$emit('pause', this.revision);
            },
            async discard() {
                this.finishing = true;
                try {
                    if (!(await this.flush())) return;
                    await this.request('DELETE', { revision: this.revision });
                    this.$emit('pause', 0);
                } catch (error) {
                    this.error = error.message;
                    if (error.status === 409) this.conflict = true;
                } finally { this.finishing = false; this.confirmDiscard = false; }
            },
            async finish() {
                if (this.finishing || this.conflict || this.unfinished.length || !this.sets.length) return;
                this.finishing = true;
                try {
                    if (!(await this.flush())) return;
                    await this.save(this.day, this.item.slot, 'complete', {
                        tracking: this.draft.tracking, draft_revision: this.revision,
                    }, false);
                    this.$emit('finished');
                } catch (error) {
                    this.error = error.message;
                    if (error.status === 409) this.conflict = true;
                } finally { this.finishing = false; }
            },
        },
        template: `
        <div class="guide" @keydown.esc.prevent.stop="pause">
          <header class="guide-head">
            <div><p>Guided session · <time :datetime="day">{{ formatDay(day) }}</time></p>
              <h1 id="guided-title" tabindex="-1" ref="title">{{ block.title }}</h1></div>
            <button type="button" class="guide-secondary" @click="pause" :disabled="loading || finishing">{{ draft && !conflict ? 'Save and exit' : 'Back to journal' }}</button>
          </header>
          <p v-if="loading" role="status">Opening your lift…</p>
          <div v-if="error" role="alert" class="guide-error">{{ error }}
            <button v-if="conflict || !draft" type="button" @click="reload">Reload saved draft</button>
            <button v-else-if="saved !== JSON.stringify(draft)" type="button" @click="flush">Retry save</button>
          </div>
          <div v-if="draft && !loading" class="guide-columns">
            <nav class="guide-route" aria-label="Lift exercises">
              <button v-for="(move,index) in moves" :key="move.id" type="button" :disabled="conflict || finishing"
                :aria-current="draft.view === 'exercise' && current?.id === move.id ? 'step' : null" @click="selectMove(move)">
                <span>{{ index + 1 }}</span><span>{{ move.title }}<small>{{ skipped.includes(move.id) ? 'Skipped' : workingCount(move) + ' / ' + move.sets + ' working sets' }}</small></span>
              </button>
              <button type="button" :disabled="conflict || finishing" :aria-current="draft.view === 'review' ? 'step' : null" @click="review">Review session</button>
            </nav>
            <section class="guide-main">
              <fieldset :disabled="conflict || finishing">
                <template v-if="draft.view === 'exercise' && current">
                  <header><p>Exercise {{ currentIndex + 1 }} of {{ moves.length }}</p><h2 ref="exerciseTitle" tabindex="-1">{{ current.title }}</h2></header>
                  <label v-if="variants.length > 1">Exercise variation<select :value="selectedExercise.id" @change="setVariant($event.target.value)">
                      <option v-for="move in variants" :key="move.id" :value="move.id">{{ move.title }}</option>
                  </select></label>
                  <p class="guide-prescription"><strong>{{ current.sets }} {{ current.sets === 1 ? 'set' : 'sets' }} × {{ selectedExercise.reps }}</strong><span>{{ current.rir }}{{ current.rir_min != null ? ' RIR' : '' }}</span></p>
                  <div class="guide-last"><h3>Last comparable working set</h3>
                    <template v-if="comparable"><time :datetime="comparable.day">{{ formatDay(comparable.day) }}</time><p>{{ setText(comparable) }}</p></template>
                    <template v-else><p>No matching setup logged.</p><p v-if="priorSets.length">Last recorded setup · {{ formatDay(priorSets[0].day) }} · {{ setText(priorSets[0]) }}</p></template></div>
                  <template v-if="!skipped.includes(current.id)">
                    <form class="guide-form" @submit.prevent="recordSet">
                      <h3>Record a set</h3>
                      <div class="guide-grid">
                        <label>Set class<select :value="input.set_class" @change="updateInput({set_class:$event.target.value})">
                          <option v-for="(text,key) in classes" :key="key" :value="key">{{ text }}</option></select></label>
                        <label>Load convention<select :value="input.load_convention" @change="updateInput({load_convention:$event.target.value})">
                          <option value="">Unspecified</option><option v-for="(text,key) in conventions" :key="key" :value="key">{{ text }}</option></select></label>
                        <label>External load (kg)<input type="number" step="any" min="0" :max="input.load_convention === 'bodyweight' ? 0 : 1000" :value="input.load_kg ?? ''" @input="updateInput({load_kg:$event.target.value})"></label>
                        <label v-if="selectedExercise.unit !== 'seconds' || hasActual({reps:input.reps})">Reps{{ selectedExercise.per_side ? ' per side' : '' }}<input type="number" min="1" max="9999" step="1" :required="!input.seconds" :value="input.reps ?? ''" @input="updateInput({reps:$event.target.value})"></label>
                        <label v-if="selectedExercise.unit === 'seconds' || hasActual({seconds:input.seconds})">Hold seconds{{ selectedExercise.per_side ? ' per side' : '' }}<input type="number" min="1" max="3600" step="1" :required="!input.reps" :value="input.seconds ?? ''" @input="updateInput({seconds:$event.target.value})"></label>
                        <label>Reps in reserve (RIR)<input type="number" min="0" max="20" step="1" :value="input.rir ?? ''" @input="updateInput({rir:$event.target.value})"></label>
                      </div>
                      <details class="guide-setup"><summary>Assistance, variation and symptoms</summary>
                        <div class="guide-grid"><label>Assistance<input maxlength="160" :value="input.assistance || ''" @input="updateInput({assistance:$event.target.value})"></label>
                        <label>Setup variation<input maxlength="160" :value="input.variation || ''" @input="updateInput({variation:$event.target.value})"></label>
                        <label>Symptoms<input maxlength="500" :value="input.symptom_note || ''" @input="updateInput({symptom_note:$event.target.value})"></label></div>
                      </details>
                      <div class="guide-buttons"><button type="submit" class="journal-primary">Record set</button>
                        <button v-if="hasActual(input)" type="button" class="guide-secondary" @click="clearInput">Clear entry</button></div>
                    </form>
                    <set-voice-entry :key="day + item.slot + selectedExercise.id + ':' + voiceKey" :exercise-id="selectedExercise.id" :disabled="conflict || finishing" @apply="applyVoiceSet" @locked="$emit('locked')"></set-voice-entry>
                  </template>
                  <p v-else class="guide-last">Marked skipped.</p>
                  <ul v-if="rowsFor(current).length" class="guide-sets">
                    <li v-for="(row,i) in rowsFor(current)" :key="row.index"><span><b>Set {{ i + 1 }} · {{ classes[row.set.set_class] }}</b>
                      <small>{{ labelFor(row.set.exercise_id) }} · {{ setText(row.set) }}</small></span>
                      <button type="button" class="guide-text" :aria-label="'Remove set ' + (i + 1)" @click="removeSet(row.index)">Remove</button></li>
                  </ul>
                  <div class="guide-buttons"><button type="button" class="guide-secondary" @click="next">{{ currentIndex + 1 < moves.length ? 'Next exercise' : 'Review session' }}</button>
                    <button type="button" class="guide-text" :disabled="workingCount(current) > 0 || variants.some(v => hasActual(draft.inputs[v.id]))" @click="skipMove">{{ skipped.includes(current.id) ? 'Undo skip' : 'Skip exercise' }}</button></div>
                </template>
                <template v-else>
                  <header><p>{{ formatDay(day) }}</p><h2 ref="reviewTitle" tabindex="-1">Review session</h2></header>
                  <ul class="guide-sets">
                    <li v-for="move in moves" :key="move.id"><span><b>{{ move.title }}</b>
                      <small>{{ skipped.includes(move.id) ? 'Skipped' : rowsFor(move).length ? workingCount(move) + ' working · ' + rowsFor(move).length + ' total sets' : 'Unlogged' }}</small></span>
                      <button type="button" class="guide-text" @click="selectMove(move)">Review exercise</button></li>
                  </ul>
                  <p v-if="unfinished.length" class="guide-note">Record or clear the unfinished entry for {{ unfinished.map(labelFor).join(', ') }} before finishing.</p>
                  <p v-else-if="!sets.length" class="guide-note">Record a set to finish this lift.</p>
                  <button type="button" class="journal-primary" :disabled="!sets.length || unfinished.length || finishing" @click="finish">{{ finishing ? 'Finishing…' : 'Finish lift' }}</button>
                </template>
              </fieldset>
              <p class="guide-status" role="status">{{ message || (pending ? 'Saving draft…' : error ? '' : 'Draft saved') }}</p>
              <div class="guide-discard">
                <template v-if="confirmDiscard"><p>Discard this draft and its recorded sets?</p>
                  <button type="button" class="guide-secondary" :disabled="finishing" @click="confirmDiscard = false">Keep draft</button>
                  <button type="button" class="guide-text" :disabled="finishing || conflict" @click="discard">Confirm discard</button>
                </template>
                <button v-else type="button" class="guide-text" :disabled="finishing || conflict" @click="confirmDiscard = true">Discard draft</button>
              </div>
            </section>
          </div>
        </div>`,
    };
})();
