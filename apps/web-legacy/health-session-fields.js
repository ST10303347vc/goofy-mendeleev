(() => {
    const setClasses = [
        ['warm-up', 'Warm-up'], ['working', 'Working'], ['practice', 'Easy practice'], ['power', 'Power'],
    ];
    const loadConventions = [
        ['dumbbell_per_hand', 'Dumbbell · per hand'], ['barbell_total', 'Barbell · total'],
        ['single_implement', 'Single implement'], ['bodyweight', 'Bodyweight'],
    ];
    const freshness = [
        'Clearly limiting movement', 'Heavy enough to affect footwork',
        'Noticeably heavy but movement normal', 'Normal', 'Springy and very fresh',
    ];

    // Empty inputs remain absent. Zero is meaningful for load, effort and RIR.
    function withField(record, key, value) {
        const result = { ...record };
        if (value === '' || value == null) delete result[key];
        else result[key] = value;
        return result;
    }

    window.HealthSessionFields = {
        name: 'HealthSessionFields',
        freshnessScale: freshness,
        props: {
            item: { type: Object, default: () => ({}) },
            exercises: { type: Array, default: () => [] },
            modelValue: { type: Object, default: () => ({}) },
        },
        emits: ['update:modelValue'],
        computed: {
            tracking() { return this.modelValue || {}; },
            sets() { return this.tracking.sets || []; },
            practice() { return this.item?.slot === 'athlete-practice' || this.item?.category === 'practice'; },
            boxing() { return this.item?.category === 'boxing'; },
            running() {
                return this.item?.slot === 'athlete-run' || this.item?.category === 'running' ||
                    ['run', 'easy-run', 'running'].includes(this.item?.exercise_id || this.item?.id);
            },
            showSets() { return this.practice || this.item?.category === 'strength' || this.sets.length > 0; },
            availableClasses() { return this.practice ? setClasses.filter(([id]) => id === 'practice') : setClasses; },
            loadConventions() { return loadConventions; },
            freshness() { return freshness; },
            plannedChoices() {
                const choices = new Map();
                for (const exercise of this.item?.prescription || []) {
                    choices.set(exercise.id, exercise);
                    for (const option of exercise.alternatives || []) choices.set(option.id, option);
                }
                return choices;
            },
            exerciseChoices() {
                const choices = new Map(this.plannedChoices);
                for (const exercise of this.exercises) {
                    if (!choices.has(exercise.id)) choices.set(exercise.id, exercise);
                }
                // Older logs can contain an exercise which has since left the catalog.
                for (const set of this.sets) {
                    if (set.exercise_id && !choices.has(set.exercise_id)) {
                        choices.set(set.exercise_id, { id: set.exercise_id, title: set.exercise_id });
                    }
                }
                return choices;
            },
            otherChoices() {
                return [...this.exerciseChoices.values()].filter(exercise => !this.plannedChoices.has(exercise.id));
            },
        },
        methods: {
            field(key, value) { this.$emit('update:modelValue', withField(this.tracking, key, value)); },
            numeric(input) { return input.value === '' || !Number.isFinite(input.valueAsNumber) ? null : input.valueAsNumber; },
            toggleSkip(id, checked) {
                const selected = new Set(this.tracking.skipped_exercises || []);
                if (checked) selected.add(id);
                else selected.delete(id);
                this.field('skipped_exercises', selected.size ? [...selected] : null);
            },
            setField(index, key, value) {
                const sets = this.sets.slice();
                sets[index] = withField(sets[index], key, value);
                this.field('sets', sets);
            },
            addSet() {
                this.field('sets', [...this.sets, { exercise_id: '', set_class: '' }]);
                this.$nextTick(() => {
                    const rows = this.$refs.setRows;
                    if (!rows?.length) return;
                    const row = rows[rows.length - 1];
                    for (const details of rows) details.open = details === row;
                    row.querySelector('select')?.focus();
                });
            },
            removeSet(index) {
                const sets = this.sets.filter((_, i) => i !== index);
                this.field('sets', sets.length ? sets : null);
                this.$nextTick(() => (this.$refs.setRows?.[index]?.querySelector('summary') || this.$refs.addSet)?.focus());
            },
            setSummary(set) {
                const details = [];
                if (set.set_class) details.push(setClasses.find(([id]) => id === set.set_class)?.[1] || set.set_class);
                if (set.reps != null) details.push(set.reps + (set.reps === 1 ? ' rep' : ' reps'));
                if (set.seconds != null) details.push(set.seconds + ' s');
                if (set.load_kg != null) details.push(set.load_kg + ' kg');
                return details.join(' · ');
            },
        },
        template: `
            <section class="session-fields" aria-label="Actual session details">
                <div v-if="showSets" class="session-fields__sets">
                    <div class="session-fields__heading">
                        <h3>{{ practice ? 'Practice sets' : 'Sets performed' }}</h3>
                        <span v-if="sets.length">{{ sets.length }} {{ sets.length === 1 ? 'set' : 'sets' }}</span>
                    </div>
                    <details v-for="(set, index) in sets" :key="index" ref="setRows" class="session-fields__set">
                        <summary>
                            <span>Set {{ index + 1 }}<template v-if="set.exercise_id"> · {{ exerciseChoices.get(set.exercise_id)?.title }}</template></span>
                            <small v-if="setSummary(set)">{{ setSummary(set) }}</small>
                        </summary>
                        <div class="session-fields__grid">
                            <label class="session-fields__wide">Exercise or alternative
                                <select :value="set.exercise_id || ''" required @change="setField(index, 'exercise_id', $event.target.value)">
                                    <option disabled value="">Choose exercise</option>
                                    <optgroup v-if="plannedChoices.size" label="Planned exercises and alternatives">
                                        <option v-for="exercise in plannedChoices.values()" :key="exercise.id" :value="exercise.id">{{ exercise.title }}</option>
                                    </optgroup>
                                    <optgroup v-if="otherChoices.length" :label="plannedChoices.size ? 'Other exercises' : 'Exercises'">
                                        <option v-for="exercise in otherChoices" :key="exercise.id" :value="exercise.id">{{ exercise.title }}</option>
                                    </optgroup>
                                </select>
                            </label>
                            <label>Set class
                                <select :value="set.set_class || ''" required @change="setField(index, 'set_class', $event.target.value)">
                                    <option disabled value="">Choose class</option>
                                    <option v-for="[key, text] in availableClasses" :key="key" :value="key">{{ text }}</option>
                                </select>
                            </label>
                            <label>Variation
                                <input type="text" maxlength="160" :value="set.variation || ''" @input="setField(index, 'variation', $event.target.value)">
                            </label>
                            <label>{{ exerciseChoices.get(set.exercise_id)?.per_side ? 'Reps per side' : 'Set reps' }}
                                <input type="number" min="1" max="9999" step="1" inputmode="numeric" :required="set.seconds == null"
                                    title="Record reps or a hold time." :value="set.reps ?? ''" @input="setField(index, 'reps', numeric($event.target))">
                            </label>
                            <label>{{ exerciseChoices.get(set.exercise_id)?.per_side ? 'Hold (seconds per side)' : 'Hold (seconds)' }}
                                <input type="number" min="1" max="3600" step="1" inputmode="numeric" :value="set.seconds ?? ''" @input="setField(index, 'seconds', numeric($event.target))">
                            </label>
                            <label>External load (kg)
                                <input type="number" min="0" :max="set.load_convention === 'bodyweight' ? 0 : 1000" step="any" inputmode="decimal" :value="set.load_kg ?? ''" @input="setField(index, 'load_kg', numeric($event.target))">
                            </label>
                            <label>Load convention
                                <select :value="set.load_convention || ''" @change="setField(index, 'load_convention', $event.target.value)">
                                    <option value="">Unspecified</option>
                                    <option v-for="[key, text] in loadConventions" :key="key" :value="key">{{ text }}</option>
                                </select>
                            </label>
                            <label>Assistance
                                <input type="text" maxlength="160" :value="set.assistance || ''" @input="setField(index, 'assistance', $event.target.value)">
                            </label>
                            <label>Reps in reserve
                                <input type="number" min="0" max="20" step="1" inputmode="numeric" :value="set.rir ?? ''" @input="setField(index, 'rir', numeric($event.target))">
                            </label>
                            <label class="session-fields__wide">Symptoms during this set
                                <input type="text" maxlength="500" :value="set.symptom_note || ''" @input="setField(index, 'symptom_note', $event.target.value)">
                            </label>
                            <button type="button" class="session-fields__remove" :aria-label="'Remove set ' + (index + 1)" @click="removeSet(index)">Remove set</button>
                        </div>
                    </details>
                    <button type="button" ref="addSet" class="session-fields__add" :disabled="sets.length >= 100" @click="addSet"><i class="ph-light ph-plus" aria-hidden="true"></i> Add set</button>
                    <details v-if="item.prescription?.length" class="session-fields__set">
                        <summary>Mark skipped exercises</summary>
                        <div class="session-fields__skips">
                            <label v-for="exercise in item.prescription" :key="exercise.id">
                                <input type="checkbox" :checked="tracking.skipped_exercises?.includes(exercise.id)"
                                    @change="toggleSkip(exercise.id, $event.target.checked)">
                                {{ exercise.title }}
                            </label>
                        </div>
                    </details>
                </div>
                <div class="session-fields__heading"><h3>Session details</h3><span>Optional</span></div>
                <div class="session-fields__grid">
                    <label v-if="running">Distance (km)
                        <input type="number" min=".001" max="1000" step="any" inputmode="decimal" :value="tracking.distance_km ?? ''" @input="field('distance_km', numeric($event.target))">
                    </label>
                    <label>Overall effort (RPE)
                        <select :value="tracking.rpe ?? ''" @change="field('rpe', $event.target.value === '' ? null : Number($event.target.value))">
                            <option value="">Unrated</option>
                            <option v-for="n in 11" :key="n" :value="n - 1">{{ n === 1 ? '0 · Rest' : n === 11 ? '10 · Maximum effort' : n - 1 }}</option>
                        </select>
                    </label>
                    <label v-if="boxing" class="session-fields__wide">Leg freshness after warm-up
                        <select :value="tracking.leg_freshness ?? ''" @change="$emit('update:modelValue', {...tracking, leg_freshness: $event.target.value === '' ? null : Number($event.target.value)})">
                            <option value="">Unrated</option>
                            <option v-for="(text, i) in freshness" :key="i" :value="i + 1">{{ i + 1 }} · {{ text }}</option>
                        </select>
                    </label>
                    <label v-if="boxing" class="session-fields__wide">Stamina during boxing
                        <select :value="tracking.stamina ?? ''" @change="field('stamina', $event.target.value === '' ? null : Number($event.target.value))">
                            <option value="">Unrated</option>
                            <option v-for="score in 5" :key="score" :value="score">{{ score === 1 ? '1 · Could not sustain assigned pace' : score === 5 ? '5 · Comfortable at assigned pace' : score }}</option>
                        </select>
                    </label>
                    <label v-if="running" class="session-fields__wide">Could you speak in full sentences?
                        <select :value="tracking.talk_test == null ? '' : String(tracking.talk_test)"
                            @change="field('talk_test', $event.target.value === '' ? null : $event.target.value === 'true')">
                            <option value="">Unrecorded</option><option value="true">Yes</option><option value="false">No</option>
                        </select>
                    </label>
                    <label class="session-fields__wide">{{ boxing ? 'Boxing quality' : 'Session quality' }}
                        <input type="text" maxlength="500" :value="tracking.quality_note || ''" @input="field('quality_note', $event.target.value)">
                    </label>
                    <label class="session-fields__wide">Symptoms
                        <input type="text" maxlength="500" :value="tracking.symptom_note || ''" @input="field('symptom_note', $event.target.value)">
                    </label>
                    <label class="session-fields__wide">Adjustments or substitutions
                        <input type="text" maxlength="500" :value="tracking.adjustment || ''" @input="field('adjustment', $event.target.value)">
                    </label>
                </div>
            </section>`,
    };
})();
