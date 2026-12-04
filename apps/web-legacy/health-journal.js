(() => {
    const dateLabel = new Intl.DateTimeFormat('en-US', { weekday: 'long', month: 'long', day: 'numeric', year: 'numeric' });
    const weekday = new Intl.DateTimeFormat('en-US', { weekday: 'short' });
    const sessionDate = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', year: 'numeric' });
    const categories = {
        strength: ['Strength', 'ph-barbell'], boxing: ['Boxing', 'ph-boxing-glove'],
        conditioning: ['Conditioning', 'ph-heartbeat'], movement: ['Movement', 'ph-person-simple-walk']
    };
    function offsetDay(day, offset) {
        const date = new Date(day + 'T12:00:00Z');
        date.setUTCDate(date.getUTCDate() + offset);
        return date.toISOString().slice(0, 10);
    }

    function activityDuration(item) {
        const seconds = item.tracking?.duration_seconds;
        if (!seconds) return item.minutes ? `${item.minutes} min` : '';
        const minutes = Math.floor(seconds / 60);
        return [minutes && `${minutes} min`, seconds % 60 && `${seconds % 60} sec`].filter(Boolean).join(' ');
    }

    window.HealthJournal = {
        components: {
            HealthBodyMap: window.HealthBodyMap, HealthAnalytics: window.HealthAnalytics,
            HealthEssentials: window.HealthEssentials, HealthBodyweight: window.HealthBodyweight, HealthQuit: window.HealthQuit,
            HealthBriefing: window.HealthBriefing, HealthSessionFields: window.HealthSessionFields,
            AthleteJournal: window.AthleteJournal, GuidedLift: window.GuidedLift
        },
        props: ['training', 'plan', 'initialSlot', 'initialAction', 'save', 'busy', 'water', 'waterBusy',
            'logWater', 'habits', 'addGoal', 'logLapse', 'saveWeight', 'configureAthlete', 'saveRecovery'],
        emits: ['close', 'locked', 'draft-changed', 'assistant'],
        watch: {
            'training.day'(day) {
                this.weekOffset = 0;
                this.selectDay(day);
            },
            'editor.exercise_id'(current, previous) {
                if (this.editor && previous != null && current !== previous) this.editor.tracking = {};
            }
        },
        data() {
            return {
                day: this.training.day, weekOffset: 0, focusedSlot: this.initialSlot,
                editor: null, guided: null, briefingOpen: false, message: '', error: ''
            };
        },
        computed: {
            isToday() { return this.day === this.training.day; },
            history() { return this.training.history || []; },
            entries() { return this.history.filter(item => item.day === this.day); },
            dates() {
                if (!this.training.day) return [];
                return Array.from({ length: 7 }, (_, i) => {
                    const day = offsetDay(this.training.day, i - 6 - this.weekOffset * 7);
                    const local = new Date(day + 'T12:00:00');
                    const records = this.history.filter(item => item.day === day);
                    const basics = this.training.daily_basics?.[day];
                    const waterMl = day === this.water?.date ? this.water.total_ml : basics?.water_ml;
                    return { day, name: weekday.format(local), number: local.getDate(), label: dateLabel.format(local),
                        essentials: waterMl > 0 || Object.keys(basics?.reminders || {}).length > 0,
                        completed: records.some(item => item.status === 'completed'),
                        skipped: records.some(item => item.status === 'skipped') };
                });
            },
            dayLabel() { return this.day ? dateLabel.format(new Date(this.day + 'T12:00:00')) : ''; },
            rows() {
                const planned = this.isToday ? this.plan : [];
                const slots = new Set(planned.map(item => item.slot));
                const planRows = planned.map(item => {
                    const record = this.entries.find(entry => entry.slot === item.slot);
                    return { ...item, ...record, status: record?.status || item.status || 'pending' };
                });
                return [...planRows, ...this.entries.filter(entry => !slots.has(entry.slot))];
            },
            focused() { return this.rows.find(item => item.slot === this.focusedSlot); },
            dueLift() { return this.isToday ? this.rows.find(item => this.canGuide(item)) : null; },
            savedLifts() {
                return (this.training.guided_drafts || []).filter(item =>
                    item.day !== this.training.day || this.dueLift?.slot !== item.slot);
            },
            chosenExercise() { return this.training.exercises?.find(item => item.id === this.editor?.exercise_id); },
            previousSession() {
                if (!this.editor) return null;
                const { slot, exercise_id, manual } = this.editor;
                const fixedSession = !manual && !this.focused?.exercise_options?.length &&
                    (this.focused?.kind === 'session' || this.focused?.slot.startsWith('custom-'));
                if (exercise_id ? !this.chosenExercise : !fixedSession) return null;

                // History is newest first, including the recording time within each day.
                const current = this.history.findIndex(entry => entry.day === this.day && entry.slot === slot);
                const entry = this.history.find((entry, index) => {
                    if (entry.status !== 'completed' || entry.day > this.day || (current >= 0 && index <= current)) return false;
                    if (exercise_id) return entry.exercise_id === exercise_id;
                    // The boxing slot hosts separate fitness, technique and sparring sessions.
                    return !entry.exercise_id && entry.slot === slot && entry.title === this.focused.title;
                });
                if (!entry) return null;
                return {
                    day: entry.day, date: sessionDate.format(new Date(entry.day + 'T12:00:00')),
                    minutes: entry.minutes, reps: entry.reps,
                };
            },
            options() {
                const exercises = this.training.exercises || [];
                return this.editor?.manual ? exercises : exercises.filter(item => this.focused?.exercise_options?.includes(item.id));
            },
            mapEntries() {
                if (this.editor) return [];
                return this.focused ? [this.focused] : this.entries;
            },
            worked() { return this.musclesFor('completed'); },
            skipped() { return this.musclesFor('skipped'); },
            preview() {
                if (this.editor) {
                    if (this.editor.manual || this.focused?.exercise_options?.length) return this.chosenExercise?.muscle_groups || [];
                    return this.focused?.muscle_groups || [];
                }
                return this.focused?.status === 'pending' ? this.focused.muscle_groups || [] : [];
            },
            mapCaption() {
                if (this.editor) return this.chosenExercise?.title || this.focused?.title || 'Activity preview';
                return this.focused?.title || (this.isToday ? 'Today’s overview' : this.dayLabel);
            }
        },
        mounted() {
            this.$refs.back.focus();
            if (!this.focused || !this.initialAction) return;
            if (this.initialAction === 'complete' && this.canGuide(this.focused)) this.openGuide(this.focused);
            else if (this.focused.exercise_options?.length ||
                (this.initialAction === 'complete' && this.training.athlete_plan)) this.edit(this.focused, this.initialAction);
            else this.submitQuick(this.focused, this.initialAction);
        },
        methods: {
            activityDuration,
            canGuide(item) {
                return ['athlete-lift-a', 'athlete-lift-b'].includes(item.slot) && item.status === 'pending' && !!item.prescription?.length;
            },
            guideLabel(item) { return (item.guided_revision ? 'Resume ' : 'Start ') + item.title; },
            openGuide(item) {
                this.editor = null;
                this.guided = { day: item.day || this.training.day, item };
                this.message = '';
                this.error = '';
            },
            leaveGuide(finished = false) {
                const { day, item } = this.guided;
                this.guided = null;
                this.selectDay(this.training.day);
                this.weekOffset = 0;
                if (finished && day === this.day) this.focusedSlot = item.slot;
                if (finished) this.message = item.title + ' saved for ' + sessionDate.format(new Date(day + 'T12:00:00')) + '.';
                else this.$emit('draft-changed');
                this.$nextTick(() => (this.$refs.guidedLaunch || this.$refs.back)?.focus());
            },
            savedDay(day) { return sessionDate.format(new Date(day + 'T12:00:00')); },
            musclesFor(status) {
                return [...new Set(this.mapEntries.filter(item => item.status === status).flatMap(item => item.muscle_groups || []))];
            },
            category(item) {
                return categories[item.category] || ['Workout', 'ph-barbell'];
            },
            selectDay(day) {
                this.day = day;
                this.focusedSlot = null;
                this.editor = null;
                this.message = '';
                this.error = '';
            },
            changeWeek(by) {
                this.weekOffset += by;
                this.selectDay(offsetDay(this.day, -7 * by));
            },
            showRow(item) {
                this.focusedSlot = this.focusedSlot === item.slot ? null : item.slot;
                this.message = '';
                this.error = '';
            },
            edit(item, action = 'complete') {
                const manual = !item || item.source === 'manual';
                if (!item && !this.isToday) {
                    this.weekOffset = 0;
                    this.selectDay(this.training.day);
                }
                this.focusedSlot = item?.slot || null;
                this.editor = {
                    manual, slot: item?.slot || crypto.randomUUID(), action,
                    exercise_id: item?.exercise_id || (manual ? (this.training.exercises?.[0]?.id || '') : ''),
                    minutes: item?.minutes ?? '', reps: item?.reps ?? '',
                    tracking: item?.tracking ? JSON.parse(JSON.stringify(item.tracking)) : {}
                };
                this.message = '';
                this.error = '';
                this.$nextTick(() => this.$refs.formHeading?.focus());
            },
            cancelEdit() {
                const slot = this.focusedSlot;
                this.editor = null;
                this.message = '';
                this.error = '';
                this.$nextTick(() => this.focusRow(slot));
            },
            focusRow(slot) {
                const button = this.$refs.rowButtons?.find(el => el.dataset.slot === slot);
                (button || this.$refs.add)?.focus();
            },
            usePreviousNumbers() {
                if (this.previousSession.minutes != null) this.editor.minutes = this.previousSession.minutes;
                if (this.previousSession.reps != null) this.editor.reps = this.previousSession.reps;
                this.message = 'Previous numbers copied into this entry.';
            },
            async persist(slot, action, data, manual) {
                if (this.busy) return;
                this.error = '';
                try {
                    await this.save(this.day, slot, action, data, manual);
                    this.editor = null;
                    this.focusedSlot = action === 'undo' ? null : slot;
                    this.message = action === 'undo' ? 'Entry undone.' : action === 'skip' ? 'Workout marked as skipped.' : 'Workout logged.';
                    this.$nextTick(() => {
                        if (action === 'undo') this.focusRow(slot);
                        else {
                            this.$refs.mapHeading?.focus({ preventScroll: true });
                            if (window.matchMedia('(max-width: 740px)').matches) this.$refs.mapCard?.scrollIntoView({ block: 'start' });
                        }
                    });
                } catch (error) {
                    this.error = error.message || 'Could not save this activity. Try again.';
                }
            },
            submitQuick(item, action) {
                return this.persist(item.slot, action, null, item.source === 'manual');
            },
            submitEditor() {
                const { slot, manual, action, exercise_id, minutes, reps, tracking } = this.editor;
                const details = {};
                if (exercise_id) details.exercise_id = exercise_id;
                else if (this.focused?.exercise_options?.length && action === 'skip') details.exercise_id = null;
                if (manual) details.status = action === 'skip' ? 'skipped' : 'completed';
                if (action !== 'skip') {
                    details.minutes = minutes === '' ? null : Number(minutes);
                    details.reps = reps === '' ? null : Number(reps);
                    details.tracking = {...tracking};
                    if (details.minutes !== (this.focused?.minutes ?? null)) delete details.tracking.duration_seconds;
                }
                return this.persist(slot, action, details, manual);
            }
        },
        template: `
        <section class="journal" role="dialog" aria-modal="true" :aria-labelledby="guided ? 'guided-title' : 'journal-title'">
          <guided-lift v-if="guided" :key="guided.day + guided.item.slot" :day="guided.day" :item="guided.item"
              :history="history" :save="save" @pause="leaveGuide(false)" @finished="leaveGuide(true)" @locked="$emit('locked')"></guided-lift>
          <div v-else class="journal-shell">
            <nav class="journal-crumb" aria-label="Location">
              <button type="button" ref="back" @click="$emit('close')"><i class="ph-light ph-arrow-left" aria-hidden="true"></i> Dashboard</button>
              <span aria-hidden="true">/</span><span>Health</span>
            </nav>
            <header class="journal-heading">
              <div><h1 id="journal-title">Health journal</h1><p>{{ dayLabel }}</p></div>
              <div class="journal-heading-actions">
                <button v-if="dueLift" ref="guidedLaunch" type="button" class="journal-primary" :disabled="busy || !!editor" @click="openGuide(dueLift)">{{ guideLabel(dueLift) }}</button>
                <button type="button" class="journal-briefing-toggle" :aria-expanded="briefingOpen" aria-controls="journal-briefing" @click="briefingOpen = !briefingOpen">
                  <i class="ph-light ph-headphones" aria-hidden="true"></i> Briefing
                </button>
                <button type="button" class="journal-text-action" :disabled="busy || !!editor" @click="$emit('assistant', $event)" aria-haspopup="dialog"><i class="ph-light ph-sparkle" aria-hidden="true"></i> Assistant</button>
                <button type="button" ref="add" class="journal-primary" :disabled="busy || !training.day || !!editor" @click="edit(null)"><i class="ph-light ph-plus" aria-hidden="true"></i> {{ isToday ? 'Log activity' : 'Log today' }}</button>
              </div>
            </header>
            <div id="journal-briefing" :hidden="!briefingOpen">
              <health-briefing v-if="briefingOpen" :training="training" @locked="$emit('locked')"></health-briefing>
            </div>
            <div v-if="!training.day" class="journal-empty" role="status">Loading your training journal…</div>
            <template v-else>
              <nav class="journal-calendar" aria-label="Health journal days, last four weeks">
                <button type="button" class="journal-arrow" aria-label="Previous seven days" :disabled="busy || weekOffset === 3" @click="changeWeek(1)"><i class="ph-light ph-caret-left"></i></button>
                <button v-for="date in dates" :key="date.day" type="button" class="journal-date" :disabled="busy" :aria-label="date.label + (date.completed ? ', activity logged' : '') + (date.skipped ? ', skipped activity' : '') + (date.essentials ? ', daily essentials logged' : '')" :aria-pressed="date.day === day" @click="selectDay(date.day)">
                  <span>{{ date.day === training.day ? 'Today' : date.name }}</span><strong>{{ date.number }}</strong>
                  <span class="journal-marks" aria-hidden="true"><b v-if="date.completed"></b><b v-if="date.skipped" class="skip"></b><i v-if="date.essentials" class="ph-light ph-check-square" title="Daily essentials logged"></i></span>
                </button>
                <button type="button" class="journal-arrow" aria-label="Next seven days" :disabled="busy || weekOffset === 0" @click="changeWeek(-1)"><i class="ph-light ph-caret-right"></i></button>
              </nav>
              <section v-if="isToday && savedLifts.length" class="journal-saved-lifts" aria-label="Saved lifts">
                <h2>Saved lifts</h2>
                <button v-for="lift in savedLifts" :key="lift.day + lift.slot" type="button" class="guide-secondary" :disabled="busy || !!editor"
                    @click="openGuide(lift)">Resume {{ lift.title }} · {{ savedDay(lift.day) }}</button>
              </section>
              <health-essentials :day="day" :today="training.day" :water="water" :daily-basics="training.daily_basics"
                  :athlete-plan="training.athlete_plan" :plan-blocks="training.today"
                  :save="save" :busy="busy" :log-water="logWater" :water-busy="waterBusy"></health-essentials>
              <athlete-journal :training="training" :day="day" :busy="busy" :configure="configureAthlete"
                  :save-recovery="saveRecovery" :save-workout="save"></athlete-journal>
              <div class="journal-columns">
                <article ref="mapCard" class="journal-card journal-map">
                  <header class="journal-card-head"><div><h2 ref="mapHeading" tabindex="-1">Muscle map</h2><p>{{ mapCaption }}</p></div>
                    <button v-if="focused && !editor" type="button" class="journal-text-action" @click="focusedSlot = null">Show whole day</button>
                    <i v-else class="ph-light ph-person-arms-spread journal-head-icon" aria-hidden="true"></i>
                  </header>
                  <health-body-map :entries="editor ? [] : focused ? [focused] : rows" :day="day"
                      :exercises="training.exercises" :history="history" :preview="preview" :preview-title="mapCaption"
                      :worked="worked" :skipped="skipped"></health-body-map>
                  <p v-if="focused && !editor && focused.status !== 'pending' && !focused.muscle_groups?.length && !focused.prescription?.length" class="journal-feedback">No muscle targets recorded for this entry.</p>
                </article>
                <section class="journal-card journal-log">
                  <template v-if="editor">
                    <header class="journal-card-head"><div><h2 ref="formHeading" tabindex="-1">{{ editor.manual ? 'Log activity' : 'Log workout' }}</h2><p>{{ isToday ? 'Today' : dayLabel }}</p></div>
                      <button type="button" class="journal-icon-action" aria-label="Cancel activity entry" :disabled="busy" @click="cancelEdit"><i class="ph-light ph-x"></i></button>
                    </header>
                    <form class="journal-form" @submit.prevent="submitEditor">
                      <fieldset :disabled="busy">
                        <label v-if="editor.manual || focused?.exercise_options?.length">Exercise
                          <select v-model="editor.exercise_id" :required="editor.manual || editor.action === 'complete'">
                            <option :disabled="editor.manual || editor.action === 'complete'" value="">{{ editor.action === 'skip' && !editor.manual ? 'Movement unspecified' : 'Choose a movement' }}</option>
                            <option v-for="exercise in options" :key="exercise.id" :value="exercise.id">{{ exercise.title }}</option>
                          </select>
                        </label>
                        <h3 v-else>{{ focused?.title }}</h3>
                        <div class="journal-switch" role="group" aria-label="Workout outcome">
                          <button type="button" :aria-pressed="editor.action === 'complete'" @click="editor.action = 'complete'"><i class="ph-light ph-check" aria-hidden="true"></i> Completed</button>
                          <button type="button" :aria-pressed="editor.action === 'skip'" @click="editor.action = 'skip'"><i class="ph-light ph-minus" aria-hidden="true"></i> Skipped</button>
                        </div>
                        <div v-if="previousSession" class="journal-previous">
                          <div><span class="journal-previous-label">Last completed</span>
                            <p><time :datetime="previousSession.day">{{ previousSession.date }}</time>
                              <span v-if="previousSession.minutes != null"> · {{ previousSession.minutes }} min</span>
                              <span v-if="previousSession.reps != null"> · {{ previousSession.reps }} {{ previousSession.reps === 1 ? 'rep' : 'reps' }}</span></p>
                          </div>
                          <button v-if="editor.action === 'complete' && (previousSession.minutes != null || previousSession.reps != null)"
                                  type="button" class="journal-text-action" @click="usePreviousNumbers">Use previous numbers</button>
                        </div>
                        <div v-if="editor.action === 'complete'" class="journal-metrics">
                          <label>Minutes<input v-model="editor.minutes" type="number" inputmode="numeric" min="1" max="1440" step="1" placeholder="Optional"></label>
                          <label>Reps<input v-model="editor.reps" type="number" inputmode="numeric" min="1" max="9999" step="1" placeholder="Optional"></label>
                        </div>
                        <health-session-fields v-if="editor.action === 'complete' && (focused || chosenExercise)"
                            :item="chosenExercise || focused" :exercises="training.exercises"
                            v-model="editor.tracking"></health-session-fields>
                        <button type="submit" class="journal-primary">{{ busy ? 'Saving…' : 'Save activity' }}</button>
                      </fieldset>
                    </form>
                  </template>
                  <template v-else>
                    <header class="journal-card-head"><div><h2>{{ isToday ? 'Today’s training' : 'Training log' }}</h2><p>{{ entries.length }} {{ entries.length === 1 ? 'entry' : 'entries' }} recorded</p></div><i class="ph-light ph-list-checks journal-head-icon" aria-hidden="true"></i></header>
                    <div v-if="!rows.length" class="journal-empty"><i class="ph-light ph-calendar-blank"></i><p>{{ isToday ? 'No workouts scheduled today.' : 'No workouts logged for this day.' }}</p></div>
                    <ul class="journal-rows">
                      <li v-for="item in rows" :key="item.slot" :class="{focused: item.slot === focusedSlot}">
                        <button ref="rowButtons" type="button" class="journal-row" :data-slot="item.slot" :aria-pressed="item.slot === focusedSlot" @click="showRow(item)">
                          <span class="journal-activity-icon" aria-hidden="true"><i class="ph-light" :class="category(item)[1]"></i></span>
                          <span class="journal-row-label"><strong>{{ item.title }}</strong><small>{{ category(item)[0] }}<template v-if="item.optional"> · Optional</template><template v-if="activityDuration(item)"> · {{ activityDuration(item) }}</template><template v-if="item.tracking?.distance_km"> · {{ item.tracking.distance_km }} km</template><template v-if="item.reps"> · {{ item.reps }} reps</template></small></span>
                        </button>
                        <div class="journal-row-foot">
                          <span class="journal-status" :class="item.status"><i aria-hidden="true"></i>{{ {pending:'Planned', completed:'Completed', skipped:'Skipped'}[item.status] }}</span>
                          <div v-if="(isToday && plan.some(p => p.slot === item.slot)) || item.source === 'manual'" class="journal-actions">
                            <template v-if="item.status === 'pending'">
                              <button type="button" :disabled="busy" @click="item.exercise_options?.length ? edit(item, 'skip') : submitQuick(item, 'skip')">Skip</button>
                              <button type="button" class="emphasis" :disabled="busy" :aria-label="'Log ' + item.title" @click="edit(item)">Log</button>
                            </template>
                            <template v-else>
                              <button type="button" :disabled="busy" :aria-label="'Undo ' + item.title" @click="submitQuick(item, 'undo')">Undo</button>
                              <button type="button" class="emphasis" :disabled="busy" :aria-label="'Edit ' + item.title" @click="edit(item, item.status === 'skipped' ? 'skip' : 'complete')">Edit</button>
                            </template>
                          </div>
                        </div>
                      </li>
                    </ul>
                    <div v-if="isToday && training.today?.some(item => item.kind === 'recovery')" class="journal-rest"><i class="ph-light ph-leaf"></i> Scheduled recovery day</div>
                    <div v-if="isToday && training.tomorrow" class="journal-next"><span>Tomorrow</span><strong>{{ training.tomorrow.title }}</strong></div>
                  </template>
                  <p v-if="error" class="journal-error" role="alert">{{ error }}</p>
                  <p class="journal-feedback" role="status">{{ message }}</p>
                </section>
              </div>
              <div class="journal-health-records" :class="{ 'journal-health-records-today': isToday }">
                <health-bodyweight :day="day" :today="training.day" :bodyweight="training.bodyweight" :save-weight="saveWeight"></health-bodyweight>
                <health-quit :is-today="isToday" :habits="habits" :add-goal="addGoal" :log-lapse="logLapse"></health-quit>
              </div>
              <health-analytics :entries="history" :day="training.day" :exercises="training.exercises"></health-analytics>
            </template>
          </div>
        </section>`
    };
})();
