(() => {
    const units = {
        dumbbell_per_hand: 'kg per hand', barbell_total: 'kg total',
        single_implement: 'kg', bodyweight: 'kg added'
    };
    const dateFmt = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
    const labelDate = day => dateFmt.format(new Date(day + 'T12:00:00Z'));
    const emptyRecovery = () => ({ sleep_hours: '', soreness: '', protein_g: '', symptom_note: '' });
    const recoveryPairs = [
        { label: 'Tuesday legs and Friday sparring', days: [['tuesday', 'Tuesday legs'], ['friday', 'Friday sparring']] },
        { label: 'Weekend load and Monday fitness', days: [['saturday', 'Saturday legs'], ['sunday', 'Sunday run'], ['monday', 'Following Monday fitness']] },
    ];

    window.AthleteJournal = {
        props: ['training', 'day', 'busy', 'configure', 'saveRecovery', 'saveWorkout'],
        data() { return { pending: false, error: '', status: '', recoveryDraft: emptyRecovery(), editingRecovery: false }; },
        watch: { day() { this.editingRecovery = false; this.error = ''; this.status = ''; } },
        computed: {
            plan() { return this.training.athlete_plan; },
            eightWeek() { return this.plan?.total_weeks === 8; },
            isToday() { return this.day === this.training.day; },
            startsOn() {
                return this.training.athlete_start_suggestion;
            },
            agenda() { return this.training.today.filter(item => item.kind !== 'reminder'); },
            lift() { return this.agenda.find(item => item.prescription?.length); },
            recovery() { return this.training.daily_basics?.[this.day]?.recovery; },
            weeklyEntries() {
                const startDate = new Date(this.day + 'T12:00:00Z');
                const firstDay = this.eightWeek ? 5 : 1;
                startDate.setUTCDate(startDate.getUTCDate() - (startDate.getUTCDay() - firstDay + 7) % 7);
                const start = startDate.toISOString().slice(0, 10);
                const endDate = new Date(startDate);
                endDate.setUTCDate(endDate.getUTCDate() + 6);
                return (this.training.history || []).filter(row =>
                    row.day >= start && row.day <= endDate.toISOString().slice(0, 10) && row.status === 'completed');
            },
            weeklyWork() {
                const counts = new Map();
                const catalog = new Map(this.training.exercises.map(item => [item.id, item.title]));
                for (const row of this.weeklyEntries) {
                    for (const set of row.tracking?.sets || []) {
                        if (set.set_class !== 'working') continue;
                        const title = set.variation || catalog.get(set.exercise_id) || set.exercise_id;
                        counts.set(title, (counts.get(title) || 0) + 1);
                    }
                }
                return [...counts];
            },
            weeklyBoxing() { return this.weeklyEntries.filter(item => item.category === 'boxing'); },
            isFriday() { return new Date(this.day + 'T12:00:00Z').getUTCDay() === 5; },
            scale() { return window.HealthSessionFields.freshnessScale; },
            quickScore() {
                return this.training.friday_freshness?.[this.day] ?? this.training.history?.find(row =>
                    row.day === this.day && row.slot === 'boxing' && row.status === 'completed')?.tracking?.leg_freshness;
            },
            fridayScores() {
                const records = new Map();
                for (const row of this.training.history || []) {
                    const score = row.tracking?.leg_freshness;
                    if (row.day > this.day || !Number.isInteger(score) || row.status !== 'completed'
                            || row.category !== 'boxing' || new Date(row.day + 'T12:00:00Z').getUTCDay() !== 5) continue;
                    if (!records.has(row.day) || row.slot === 'boxing') records.set(row.day, score);
                }
                for (const [day, score] of Object.entries(this.training.friday_freshness || {})) {
                    if (day <= this.day) records.set(day, score);
                }
                return [...records].sort(([a], [b]) => b.localeCompare(a));
            },
            fridayChange() {
                if (this.fridayScores.length < 2) return '';
                const [[latest, score], [prior, previous]] = this.fridayScores;
                const difference = score - previous;
                if (!difference) return labelDate(latest) + ' matched ' + labelDate(prior) + ' at ' + score + '/5.';
                const points = Math.abs(difference);
                return labelDate(latest) + ' was ' + points + (points === 1 ? ' point ' : ' points ')
                    + (difference > 0 ? 'higher' : 'lower') + ' than ' + labelDate(prior) + '.';
            },
            recoveryPairs() {
                if (!this.eightWeek) return recoveryPairs;
                return [
                    { label: 'Tuesday and Thursday before sparring', days: [['tuesday', 'Tuesday legs'], ['thursday', 'Thursday run'], ['friday', 'Friday sparring']] },
                    { label: 'Saturday legs and Monday boxing', days: [['saturday', 'Saturday legs'], ['monday', 'Following Monday boxing']] },
                ];
            },
            recoveryWeeks() { return this.training.boxing_recovery || []; },
            selectableWeek() { return Math.max(1, Math.min(this.plan?.total_weeks || 4, this.plan?.elapsed_week || 1)); },
        },
        methods: {
            labelDate,
            recoveryLines(key, row) {
                if (row.state === 'upcoming') return ['Upcoming'];
                const lines = [];
                if (key === 'friday' && row.warmup != null) lines.push('Warm-up ' + row.warmup + '/5 · ' + this.scale[row.warmup - 1]);
                if (row.state === 'skipped') return [...lines, 'Marked skipped'];
                if (row.state === 'missing') return [...lines, lines.length ? 'No session logged' : 'No entry'];
                if (key === 'tuesday' || key === 'saturday') {
                    if (row.sets != null) lines.push(row.sets + (row.sets === 1 ? ' leg set logged' : ' leg sets logged'));
                    if (row.unclassified) lines.push(row.unclassified + ' working ' + (row.unclassified === 1 ? 'set' : 'sets') + ' with unknown muscle groups');
                    return lines.length ? lines : ['Lift logged · working sets unrecorded'];
                }
                for (const session of row.sessions) {
                    const facts = [];
                    if (session.minutes != null) facts.push(session.minutes + ' min');
                    if (session.distance_km != null) facts.push(session.distance_km + ' km');
                    if (session.rpe != null) facts.push('effort ' + session.rpe + '/10');
                    if (session.leg_freshness != null && session.leg_freshness !== row.warmup) {
                        facts.push((key === 'friday' ? 'warm-up ' : 'freshness ') + session.leg_freshness + '/5');
                    }
                    if (session.talk_test != null) facts.push(session.talk_test ? 'could talk in full sentences' : 'full sentences were difficult');
                    if (row.sessions.length > 1) facts.unshift(session.title);
                    lines.push(facts.length ? facts.join(' · ') : (['sunday', 'thursday'].includes(key) ? 'Run logged' : 'Boxing logged'));
                    if (session.quality_note) lines.push('“' + session.quality_note + '”');
                }
                return lines;
            },
            async rateFriday(score) {
                if (this.busy || this.pending) return;
                this.pending = true;
                this.status = '';
                this.error = '';
                try {
                    await this.saveWorkout(this.day, 'boxing', 'freshness', { leg_freshness: score });
                    this.status = score === null ? 'Warm-up rating cleared.' : 'Warm-up rating saved.';
                } catch (error) { this.error = error.message; }
                finally { this.pending = false; }
            },
            workLabel(row) {
                const work = row.last_work;
                if (!work) return 'Find your starting load';
                const parts = [];
                if (work.load_kg != null) parts.push(work.load_kg + ' ' + (units[work.load_convention] || 'kg'));
                if (work.assistance) parts.push(work.assistance);
                if (work.variation) parts.push(work.variation);
                parts.push(labelDate(work.day));
                return parts.join(' · ');
            },
            async updatePlan(details) {
                if (this.pending) return;
                this.pending = true;
                this.error = '';
                this.status = '';
                try {
                    await this.configure(details);
                    this.status = details.week ? 'Week ' + details.week + ' selected.' : 'Your boxing block is on the calendar.';
                } catch (error) { this.error = error.message; }
                finally { this.pending = false; }
            },
            editRecovery() {
                this.recoveryDraft = { ...emptyRecovery(), ...this.recovery };
                this.editingRecovery = true;
                this.status = '';
                this.error = '';
            },
            async commitRecovery() {
                const draft = this.recoveryDraft;
                const details = {
                    sleep_hours: draft.sleep_hours === '' ? null : Number(draft.sleep_hours),
                    soreness: draft.soreness === '' ? null : Number(draft.soreness),
                    protein_g: draft.protein_g === '' ? null : Number(draft.protein_g),
                    symptom_note: draft.symptom_note,
                };
                this.error = '';
                try {
                    await this.saveRecovery(this.day, details);
                    this.editingRecovery = false;
                    this.status = 'Recovery check-in saved.';
                } catch (error) { this.error = error.message; }
            }
        },
        template: `
          <section v-if="startsOn || plan" class="athlete-journal" aria-label="Boxing strength block">
            <header class="athlete-journal__top">
              <div><h2>{{ eightWeek ? 'Eight-week boxing strength block' : 'Boxing strength block' }}</h2>
                <p v-if="plan">{{ plan.state === 'upcoming' ? 'Starts ' + labelDate(plan.start) : 'Prescription week ' + plan.current_week + ' of ' + plan.total_weeks }} · Johannesburg time</p>
                <p v-else>Boxing on Monday, Wednesday and Friday. Lift on Tuesday and Saturday.</p>
              </div>
              <div class="athlete-journal__actions">
                <button v-if="!training.athlete_eight_week_started" type="button" class="journal-primary" :disabled="pending || busy" @click="updatePlan({start:startsOn})">Start eight-week plan</button>
                <button v-if="plan" type="button" class="athlete-journal__button" :disabled="busy" @click="editRecovery">Recovery check-in</button>
              </div>
            </header>
            <template v-if="plan">
              <section v-if="isFriday" class="athlete-journal__friday" aria-label="Friday warm-up check">
                <h3>Friday warm-up check</h3>
                <p>How do your legs feel after your boxing warm-up?</p>
                <div class="athlete-journal__ratings" role="group" aria-label="Leg freshness after warm-up">
                  <button v-for="(description, i) in scale" :key="i" type="button" :disabled="busy || pending"
                    :aria-label="(i + 1) + ' of 5, ' + description" :aria-pressed="quickScore === i + 1"
                    :title="description" @click="rateFriday(i + 1)">
                    <strong>{{ i + 1 }}</strong><span>{{ ['Limiting', 'Heavy', 'Noticeable', 'Normal', 'Springy'][i] }}</span>
                  </button>
                </div>
                <div v-if="quickScore != null" class="athlete-journal__saved-rating">
                  <span>{{ quickScore }}/5 · {{ scale[quickScore - 1] }}</span>
                  <button type="button" :disabled="busy || pending" @click="rateFriday(null)">Clear rating</button>
                </div>
                <p v-if="quickScore != null && fridayChange">{{ fridayChange }}</p>
              </section>
              <div v-if="isToday && agenda.length" class="athlete-journal__today">
                <h3>Today</h3>
                <ul><li v-for="item in agenda" :key="item.slot">
                  <details v-if="eightWeek && item.steps?.length"><summary>{{ item.title }}<span v-if="item.optional"> · Optional</span></summary>
                    <ul><li v-for="step in item.steps" :key="step">{{ step }}</li></ul>
                  </details>
                  <template v-else>{{ item.title }}<span v-if="item.optional"> · Optional</span></template>
                </li></ul>
                <p v-if="plan.next_adjustment">{{ plan.next_adjustment }}</p>
              </div>
              <details v-if="isToday && lift" open class="athlete-journal__details">
                <summary>{{ lift.title }} prescription</summary>
                <div class="athlete-journal__moves">
                  <div v-for="row in lift.prescription" :key="row.id" class="athlete-journal__move">
                    <div><strong>{{ row.title }}</strong><small>{{ row.sets }} × {{ row.reps }} · {{ row.rest }} rest · {{ row.rir }}{{ row.rir_min != null ? ' RIR' : '' }}</small></div>
                    <small>{{ workLabel(row) }}<template v-if="row.adjustment"><br>{{ row.adjustment }}</template></small>
                  </div>
                </div>
                <details v-if="lift.fallback?.length" class="athlete-journal__details">
                  <summary>{{ eightWeek ? 'Reduced session' : '25–35 minute fallback' }}</summary>
                  <ul><li v-for="row in lift.fallback" :key="row.id">{{ row.title }} · {{ row.sets_max > row.sets ? row.sets + '–' + row.sets_max : row.sets }} × {{ row.reps }}</li></ul>
                </details>
              </details>
              <form v-if="editingRecovery" class="athlete-journal__recovery journal-form" @submit.prevent="commitRecovery">
                <fieldset :disabled="busy">
                  <div class="athlete-journal__measurements">
                    <label>Sleep (hours)<input v-model="recoveryDraft.sleep_hours" type="number" min="0" max="24" step="0.1"></label>
                    <label>Leg soreness (0–10)<input v-model="recoveryDraft.soreness" type="number" min="0" max="10" step="1"></label>
                    <label>Protein estimate (g)<input v-model="recoveryDraft.protein_g" type="number" min="0" max="500" step="0.1"></label>
                  </div>
                  <label>Symptoms and triggers<input v-model="recoveryDraft.symptom_note" type="text" maxlength="500"></label>
                  <div><button type="submit" class="journal-primary">Save check-in</button>
                    <button type="button" class="athlete-journal__button" @click="editingRecovery = false">Cancel</button></div>
                </fieldset>
              </form>
              <p v-else-if="recovery" class="athlete-journal__reading">
                <template v-if="recovery.sleep_hours != null">Sleep {{ recovery.sleep_hours }} hours · </template>
                <template v-if="recovery.soreness != null">Leg soreness {{ recovery.soreness }}/10 · </template>
                <template v-if="recovery.protein_g != null">Protein {{ recovery.protein_g }} g · </template>
                {{ recovery.symptom_note || 'Recovery check-in logged' }}
              </p>
              <details class="athlete-journal__details">
                <summary>Weekly review and progression</summary>
                <div class="athlete-journal__review">
                  <p v-if="plan.state === 'review'">The training block has ended. Review your logs before choosing the next block.</p>
                  <div v-if="weeklyWork.length"><h3>Working sets logged</h3><ul><li v-for="[title, count] in weeklyWork" :key="title">{{ title }} · {{ count }}</li></ul></div>
                  <p v-else>No working sets logged for the selected week.</p>
                  <div v-if="weeklyBoxing.length"><h3>Boxing logs</h3><ul><li v-for="item in weeklyBoxing" :key="item.day + item.slot">{{ item.title }} · {{ labelDate(item.day) }}<template v-if="item.tracking?.stamina != null"> · stamina {{ item.tracking.stamina }}/5</template><template v-if="item.tracking?.leg_freshness != null"> · freshness {{ item.tracking.leg_freshness }}/5</template><template v-if="item.tracking?.quality_note"> · {{ item.tracking.quality_note }}</template></li></ul></div>
                  <div class="athlete-journal__friday-review">
                    <h3>Recent Friday warm-ups</h3>
                    <p v-if="fridayChange">{{ fridayChange }}</p>
                    <ul v-if="fridayScores.length"><li v-for="[date,score] in fridayScores" :key="date">
                      <time :datetime="date">{{ labelDate(date) }}</time><strong>{{ score }}/5</strong><span>{{ scale[score - 1] }}</span>
                    </li></ul>
                    <p v-else>No Friday freshness ratings recorded in this view.</p>
                  </div>
                  <p v-if="plan.creatine_restart">Power restart · {{ labelDate(plan.creatine_restart) }}</p>
                  <label class="athlete-journal__week">Prescription week
                    <select :value="plan.current_week" :disabled="busy || pending" @change="updatePlan({week:Number($event.target.value)})">
                      <option v-for="week in selectableWeek" :key="week" :value="week">Week {{ week }}</option>
                    </select>
                  </label>
                  <p>Repeat this week if the last dose or boxing recovery was poor. Choose the next prescription after reviewing both.</p>
                </div>
              </details>
              <details v-if="eightWeek" class="athlete-journal__details">
                <summary>Eight-week schedule and tracker</summary>
                <ol class="athlete-journal__notes">
                  <li v-for="stage in plan.stages" :key="stage.week">
                    <strong>{{ labelDate(stage.start) }} – {{ labelDate(stage.end) }}</strong>
                    <p>{{ stage.progress }}</p>
                    <p>Thursday {{ stage.run_km }} km · Saturday {{ stage.rounds }} rounds of {{ stage.pushups }} push-ups, {{ stage.squats }} squats, {{ stage.rollouts }} rollouts</p>
                  </li>
                </ol>
                <div class="athlete-journal__tracker">
                  <table>
                    <caption>Logged weekly averages</caption>
                    <thead><tr><th scope="col">Week</th><th scope="col">Morning weight</th><th scope="col">Change</th><th scope="col">Sleep</th><th scope="col">Friday stamina</th></tr></thead>
                    <tbody><tr v-for="row in plan.tracker" :key="row.week">
                      <th scope="row">{{ row.week }}</th>
                      <td>{{ row.weight == null ? '—' : row.weight + ' kg' }}</td>
                      <td>{{ row.change == null ? '—' : (row.change > 0 ? '+' : '') + row.change + ' kg' }}</td>
                      <td>{{ row.sleep == null ? '—' : row.sleep + ' h' }}</td>
                      <td>{{ row.stamina == null ? '—' : row.stamina + '/5' }}</td>
                    </tr></tbody>
                  </table>
                </div>
              </details>
              <details v-if="eightWeek" class="athlete-journal__details">
                <summary>Food, creatine and hydration</summary>
                <ul class="athlete-journal__notes"><li v-for="note in plan.fuel" :key="note">{{ note }}</li></ul>
              </details>
              <details class="athlete-journal__details">
                <summary>Four-week boxing recovery</summary>
                <div v-if="recoveryWeeks.length" class="athlete-journal__recovery-report">
                  <p>{{ labelDate(recoveryWeeks[0].tuesday.day) }} – {{ labelDate(recoveryWeeks[3].monday.day) }} · Leg totals count logged working sets for quads, glutes, hamstrings or calves. Each set counts once.</p>
                  <section v-for="week in recoveryWeeks" :key="week.start" class="athlete-journal__recovery-week">
                    <h3>Week of {{ labelDate(week.start) }}</h3>
                    <div class="athlete-journal__recovery-pairs">
                      <section v-for="pair in recoveryPairs" :key="pair.label">
                        <h4>{{ pair.label }}</h4>
                        <dl><div v-for="[key,title] in pair.days" :key="key">
                          <dt>{{ title }} <time :datetime="week[key].day">{{ labelDate(week[key].day) }}</time></dt>
                          <dd v-for="(line, i) in recoveryLines(key, week[key])" :key="i">{{ line }}</dd>
                        </div></dl>
                      </section>
                    </div>
                  </section>
                </div>
              </details>
              <details class="athlete-journal__details">
                <summary>Master plan and equipment</summary>
                <ul class="athlete-journal__schedule"><li v-for="item in plan.schedule" :key="item.weekday"><strong>{{ item.weekday }}</strong> {{ item.title }}</li></ul>
                <ul class="athlete-journal__notes">
                  <li v-if="eightWeek">Starting point · 176 cm, about 61 kg, 30 push-ups, 5 pull-ups, 12 dips, 10 kneeling rollouts and 30 squats.</li>
                  <li v-else>Reported estimates · about 173 cm and 60 kg, about 39 kg of plates. The previous bench press was around 90 kg.</li>
                  <li>Home equipment · dumbbells, barbell, adjustable bench, pull-up and dip stations, bands, ankle weights and ab wheel. Verify the weight of the bar and handles before recording totals.</li>
                  <li>Previous intermittent left mid-back discomfort. Use gradual loading and modify an exercise if familiar pain returns, increases or alters technique.</li>
                  <li v-for="note in plan.notes" :key="note">{{ note }}</li>
                </ul>
              </details>
            </template>
            <p v-if="error" class="athlete-journal__error" role="alert">{{ error }}</p>
            <p v-if="status" class="athlete-journal__reading" role="status">{{ status }}</p>
          </section>`
    };
})();
