(() => {
    const formatKg = new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 });
    const formatDate = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
    const time = day => Date.parse(day + 'T00:00:00Z');
    const dateLabel = day => Number.isFinite(time(day)) ? formatDate.format(time(day)) : '';
    const dayMs = 86400000;
    const conditions = { morning: 'Comparable morning', other: 'Other conditions', unknown: 'Conditions unknown' };
    function weekOf(readings, end) {
        const rows = readings.filter(row => time(row.day) >= end - 6 * dayMs && time(row.day) <= end);
        const sum = rows.reduce((total, row) => total + Math.round(row.kg * 100), 0);
        return { count: rows.length, mean: rows.length ? Math.round(sum / rows.length) / 100 : null };
    }

    window.HealthBodyweight = {
        props: {
            day: String,
            today: String,
            bodyweight: { type: Array, default: () => [] },
            saveWeight: { type: Function, required: true },
        },
        data() {
            return { mode: 'view', input: '', condition: 'morning', measuredTime: '', saving: false, error: '', message: '' };
        },
        watch: {
            day() {
                this.mode = 'view';
                this.input = '';
                this.error = '';
                this.message = '';
            },
        },
        computed: {
            readings() {
                const start = time(this.day) - 27 * dayMs;
                return this.bodyweight.filter(row => time(row.day) >= start && row.day <= this.day && Number.isFinite(row.kg) && row.kg > 0)
                    .sort((a, b) => a.day.localeCompare(b.day));
            },
            latest() { return this.readings.at(-1); },
            selected() { return this.latest?.day === this.day ? this.latest : null; },
            selectedLabel() { return this.day === this.today ? 'today' : dateLabel(this.day); },
            morning() { return this.readings.filter(row => row.condition === 'morning'); },
            recent() { return weekOf(this.morning, time(this.day)); },
            previous() { return weekOf(this.morning, time(this.day) - 7 * dayMs); },
            change() {
                if (this.recent.count < 3 || this.previous.count < 3) return '';
                const diff = Math.round((this.recent.mean - this.previous.mean) * 100);
                if (diff === 0) return 'No change';
                return (diff > 0 ? '+' : '−') + formatKg.format(Math.abs(diff) / 100) + ' kg';
            },
            chart() {
                if (this.morning.length < 2) return null;
                const first = this.morning[0];
                const last = this.morning.at(-1);
                const firstTime = time(first.day);
                const period = time(last.day) - firstTime;
                const weights = this.morning.map(row => row.kg);
                const low = Math.min(...weights);
                const high = Math.max(...weights);
                const middle = (low + high) / 2;
                const range = Math.max(high - low, 1);
                const points = this.morning.map(row => ({
                    ...row, label: dateLabel(row.day) + ', ' + formatKg.format(row.kg) + ' kg',
                    x: 2 + 96 * (time(row.day) - firstTime) / period,
                    y: 50 - 80 * (row.kg - middle) / range,
                }));
                // A gap leaves separate measured points on the calendar axis.
                const line = points.map((point, i) => {
                    const consecutive = i > 0 && time(point.day) - time(points[i - 1].day) === 86400000;
                    return (consecutive ? 'L' : 'M') + point.x + ' ' + point.y;
                }).join(' ');
                return { points, line, start: dateLabel(first.day), end: dateLabel(last.day) };
            },
        },
        methods: {
            kg(value) { return formatKg.format(value); },
            label(day) { return dateLabel(day); },
            conditions(row) { return conditions[row.condition] || conditions.unknown; },
            edit() {
                this.input = this.selected?.kg ?? '';
                this.condition = this.selected ? this.selected.condition || 'unknown' : 'morning';
                this.measuredTime = this.selected?.measured_time || '';
                this.mode = 'edit';
                this.error = '';
                this.message = '';
                this.$nextTick(() => this.$refs.weight?.focus());
            },
            closeEditor() {
                this.mode = 'view';
                this.error = '';
                this.$nextTick(() => this.$refs.edit?.focus({ preventScroll: true }));
            },
            async store(value) {
                if (this.saving || !this.day || this.day > this.today) return;
                const day = this.day;
                this.saving = true;
                this.error = '';
                try {
                    await this.saveWeight(day, value, value === null ? {} : {
                        condition: this.condition, measured_time: this.measuredTime || null,
                    });
                    if (this.day === day) {
                        this.message = value === null ? 'Weigh-in removed.' : 'Weigh-in saved.';
                        this.closeEditor();
                    }
                } catch (error) {
                    if (this.day === day) this.error = error?.message || 'Could not save the weigh-in. Try again.';
                } finally {
                    this.saving = false;
                }
            },
        },
        template: `
            <section class="weight-journal" aria-label="Bodyweight">
                <header class="weight-journal__head">
                    <h2>Bodyweight</h2>
                    <button v-if="mode === 'view'" type="button" ref="edit" class="weight-journal__action"
                            :disabled="!day || day > today || saving" @click="edit">
                        <i class="ph-light" :class="selected ? 'ph-pencil-simple' : 'ph-plus'" aria-hidden="true"></i>
                        {{ selected ? 'Edit weigh-in' : 'Add weigh-in' }}
                    </button>
                </header>
                <form v-if="mode === 'edit'" class="weight-journal__form" @submit.prevent="store(Number(input))">
                    <label>
                        Weight for {{ selectedLabel }} (kg)
                        <input ref="weight" type="number" inputmode="decimal" required min="0.01" max="1000" step="0.01"
                               v-model="input" :disabled="saving">
                    </label>
                    <label>Conditions
                        <select v-model="condition" :disabled="saving">
                            <option value="morning">Comparable morning</option>
                            <option value="other">Other conditions</option>
                            <option value="unknown">Unknown</option>
                        </select>
                    </label>
                    <label>Local time (optional)
                        <input type="time" v-model="measuredTime" :disabled="saving">
                    </label>
                    <p class="weight-journal__hint">For comparable readings, use the same scale after using the bathroom, before food or drink, in similar clothing.</p>
                    <div class="weight-journal__actions">
                        <button type="submit" class="weight-journal__save" :disabled="saving">{{ saving ? 'Saving…' : 'Save' }}</button>
                        <button type="button" :disabled="saving" @click="closeEditor">Cancel</button>
                        <button v-if="selected" type="button" class="weight-journal__remove" :disabled="saving"
                                @click="mode = 'remove'; error = ''; $nextTick(() => $refs.keep?.focus())">Remove</button>
                    </div>
                </form>
                <div v-else-if="mode === 'remove'" class="weight-journal__confirm">
                    <p>Remove the weigh-in for {{ selectedLabel }}?</p>
                    <div class="weight-journal__actions">
                        <button type="button" ref="keep" :disabled="saving" @click="edit">Keep weigh-in</button>
                        <button type="button" class="weight-journal__remove" :disabled="saving" @click="store(null)">Remove weigh-in</button>
                    </div>
                </div>
                <p v-if="error" class="weight-journal__error" role="alert">{{ error }}</p>
                <span class="weight-journal__sr" role="status">{{ message }}</span>
                <div v-if="mode === 'view'" class="weight-journal__body has-chart">
                    <div v-if="latest" class="weight-journal__reading">
                        <p class="weight-journal__label">{{ selected ? 'Recorded' : 'Last recorded' }} · {{ label(latest.day) }}</p>
                        <p class="weight-journal__value">{{ kg(latest.kg) }} <span>kg</span></p>
                        <p class="weight-journal__note">{{ conditions(latest) }}<template v-if="latest.measured_time"> · {{ latest.measured_time }}</template></p>
                        <p v-if="!selected" class="weight-journal__note">No weigh-in for {{ selectedLabel }}.</p>
                    </div>
                    <p v-else class="weight-journal__empty">No weigh-in recorded in this view.</p>
                    <div class="weight-journal__trend">
                        <div class="weight-journal__chart-head">
                            <span class="weight-journal__label">7-day morning average</span>
                            <span>{{ recent.count }} {{ recent.count === 1 ? 'reading' : 'readings' }}</span>
                        </div>
                        <p class="weight-journal__mean">{{ recent.mean === null ? '—' : kg(recent.mean) }} <span v-if="recent.mean !== null">kg</span></p>
                        <p v-if="recent.count < 3" class="weight-journal__note">Limited data · {{ recent.count ? 'Fewer than three morning readings.' : 'No comparable morning readings in these seven days.' }}</p>
                        <p v-else-if="change" class="weight-journal__note">{{ change }} compared with the previous 7 days ({{ kg(previous.mean) }} kg, {{ previous.count }} readings).</p>
                        <p v-else class="weight-journal__note">Weekly comparison needs three morning readings in each 7-day period.</p>
                        <p v-if="chart" class="weight-journal__plot-label">Comparable morning weigh-ins</p>
                        <div v-if="chart" class="weight-journal__plot" role="img"
                             :aria-label="'Comparable morning readings from ' + chart.start + ' to ' + chart.end">
                            <svg viewBox="0 0 100 100" preserveAspectRatio="none" aria-hidden="true">
                                <path :d="chart.line" fill="none" stroke="currentColor" vector-effect="non-scaling-stroke" stroke-width="1.5"></path>
                            </svg>
                            <i v-for="point in chart.points" :key="point.day" :title="point.label" aria-hidden="true"
                               :style="{ left: point.x + '%', top: point.y + '%' }"></i>
                        </div>
                        <div v-if="chart" class="weight-journal__axis"><span>{{ chart.start }}</span><span>{{ chart.end }}</span></div>
                    </div>
                    <div class="weight-journal__foot">
                        <p class="weight-journal__note">Aim for a weigh-in every other morning under the same conditions.</p>
                        <details v-if="readings.length" class="weight-journal__history">
                            <summary>All readings ({{ readings.length }})</summary>
                            <ol>
                                <li v-for="point in readings.slice().reverse()" :key="point.day">
                                    <time :datetime="point.day">{{ label(point.day) }}<template v-if="point.measured_time"> · {{ point.measured_time }}</template></time>
                                    <span>{{ conditions(point) }}</span><strong>{{ kg(point.kg) }} kg</strong>
                                </li>
                            </ol>
                        </details>
                    </div>
                </div>
            </section>`,
    };
})();
