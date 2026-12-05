(() => {
    const formatKg = new Intl.NumberFormat('en-US', { maximumFractionDigits: 2 });
    const formatDate = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
    const dayMs = 86400000;
    const parseDayMs = day => Date.parse((day || '') + 'T00:00:00Z');
    const addDays = (day, offset) => {
        const ms = parseDayMs(day);
        if (!Number.isFinite(ms)) return day;
        return new Date(ms + offset * dayMs).toISOString().slice(0, 10);
    };
    const dateLabel = day => {
        const ms = parseDayMs(day);
        return Number.isFinite(ms) ? formatDate.format(ms) : '';
    };

    const RANGES = [
        { key: '1W', label: '1W', days: 7 },
        { key: '1M', label: '1M', days: 30 },
        { key: '3M', label: '3M', days: 90 },
        { key: 'ALL', label: 'All', days: null },
        { key: 'CUSTOM', label: 'Custom', days: null },
    ];

    window.HealthBodyweight = {
        props: {
            day: String,
            today: String,
            bodyweight: { type: Array, default: () => [] },
            saveWeight: { type: Function, required: true },
        },
        data() {
            return {
                range: '1M',
                customStart: '',
                customEnd: '',
                hoveredPoint: null,
                mode: 'view',
                entryDay: '',
                input: '',
                saving: false,
                error: '',
                message: '',
            };
        },
        watch: {
            day() {
                this.mode = 'view';
                this.hoveredPoint = null;
                this.input = '';
                this.error = '';
                this.message = '';
            },
        },
        computed: {
            ranges() { return RANGES; },
            anchorDay() { return this.day || this.today || new Date().toISOString().slice(0, 10); },
            allReadings() {
                return (this.bodyweight || [])
                    .filter(row => row.day && row.day <= this.anchorDay && Number.isFinite(row.kg) && row.kg > 0)
                    .slice()
                    .sort((a, b) => a.day.localeCompare(b.day));
            },
            selected() {
                const target = this.entryDay || this.anchorDay;
                return this.allReadings.find(r => r.day === target) || null;
            },
            selectedLabel() {
                const target = this.entryDay || this.anchorDay;
                return target === this.today ? 'today' : dateLabel(target);
            },
            rangeBounds() {
                const end = this.anchorDay;
                if (this.range === 'ALL') {
                    return {
                        start: this.allReadings[0]?.day || addDays(end, -29),
                        end,
                    };
                }
                if (this.range === 'CUSTOM') {
                    let s = this.customStart || addDays(end, -29);
                    let e = this.customEnd || end;
                    if (s > e) [s, e] = [e, s];
                    return { start: s, end: e };
                }
                const spec = RANGES.find(r => r.key === this.range) || RANGES[1];
                return { start: addDays(end, -(spec.days - 1)), end };
            },
            visibleReadings() {
                const { start, end } = this.rangeBounds;
                return this.allReadings.filter(row => row.day >= start && row.day <= end);
            },
            latestVisible() {
                return this.visibleReadings.at(-1) || this.allReadings.at(-1) || null;
            },
            activePoint() {
                return this.hoveredPoint || this.latestVisible;
            },
            rangeDelta() {
                if (this.visibleReadings.length < 2) return '';
                const first = this.visibleReadings[0].kg;
                const last = this.visibleReadings.at(-1).kg;
                const diff = Math.round((last - first) * 100) / 100;
                if (diff === 0) return '0.0 kg';
                return (diff > 0 ? '+' : '−') + formatKg.format(Math.abs(diff)) + ' kg';
            },
            chart() {
                const rows = this.visibleReadings;
                if (!rows.length) return null;

                const width = 560;
                const height = 210;
                const padLeft = 48;
                const padRight = 18;
                const padTop = 16;
                const padBottom = 28;
                const plotW = width - padLeft - padRight;
                const plotH = height - padTop - padBottom;

                let startMs = parseDayMs(this.rangeBounds.start);
                let endMs = parseDayMs(this.rangeBounds.end);
                if (!Number.isFinite(startMs) || !Number.isFinite(endMs) || endMs <= startMs) {
                    startMs = parseDayMs(rows[0].day);
                    endMs = parseDayMs(rows.at(-1).day);
                }
                const spanMs = Math.max(dayMs, endMs - startMs);

                const kgs = rows.map(r => Number(r.kg));
                const rawMin = Math.min(...kgs);
                const rawMax = Math.max(...kgs);
                const rawSpan = rawMax - rawMin;
                const padKg = Math.max(0.4, rawSpan * 0.25);
                const yMin = Math.floor((rawMin - padKg) * 2) / 2;
                const yMax = Math.ceil((rawMax + padKg) * 2) / 2;
                const ySpan = Math.max(0.5, yMax - yMin);
                const yMid = Math.round(((yMin + yMax) / 2) * 10) / 10;

                const points = rows.map(r => {
                    const t = parseDayMs(r.day);
                    const ratioX = rows.length === 1 && endMs === startMs ? 0.5 : (t - startMs) / spanMs;
                    const x = Math.round((padLeft + Math.min(1, Math.max(0, ratioX)) * plotW) * 10) / 10;
                    const ratioY = (Number(r.kg) - yMin) / ySpan;
                    const y = Math.round((padTop + (1 - ratioY) * plotH) * 10) / 10;
                    return {
                        ...r,
                        kg: Number(r.kg),
                        x,
                        y,
                        label: dateLabel(r.day) + ' · ' + formatKg.format(Number(r.kg)) + ' kg',
                    };
                });

                const path = points.map((p, i) => (i === 0 ? 'M' : 'L') + p.x + ' ' + p.y).join(' ');
                const yTop = padTop;
                const yMidPx = Math.round((padTop + plotH / 2) * 10) / 10;
                const yBot = padTop + plotH;

                const midDate = new Date((startMs + endMs) / 2).toISOString().slice(0, 10);
                return {
                    width,
                    height,
                    padLeft,
                    rightEdge: width - padRight,
                    yTop,
                    yMidPx,
                    yBot,
                    yLabels: [
                        { y: yTop + 3, text: formatKg.format(yMax) },
                        { y: yMidPx + 3, text: formatKg.format(yMid) },
                        { y: yBot + 3, text: formatKg.format(yMin) },
                    ],
                    xLabels: [
                        { x: padLeft, anchor: 'start', text: dateLabel(this.rangeBounds.start) },
                        { x: padLeft + plotW / 2, anchor: 'middle', text: dateLabel(midDate) },
                        { x: width - padRight, anchor: 'end', text: dateLabel(this.rangeBounds.end) },
                    ],
                    points,
                    path,
                };
            },
        },
        methods: {
            kg(value) { return formatKg.format(value); },
            label(day) { return dateLabel(day); },
            selectRange(key) {
                this.range = key;
                this.hoveredPoint = null;
                if (key === 'CUSTOM' && !this.customStart) {
                    this.customStart = addDays(this.anchorDay, -29);
                    this.customEnd = this.anchorDay;
                }
            },
            edit() {
                const target = this.anchorDay;
                const existing = this.allReadings.find(r => r.day === target);
                this.entryDay = target;
                this.input = existing?.kg ?? (this.latestVisible?.kg ?? '');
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
                const target = this.entryDay || this.anchorDay;
                if (this.saving || !target || target > (this.today || target)) return;
                this.saving = true;
                this.error = '';
                try {
                    await this.saveWeight(target, value, value === null ? {} : {
                        condition: 'morning',
                        measured_time: null,
                    });
                    this.message = value === null ? 'Weight removed.' : 'Weight saved.';
                    this.hoveredPoint = null;
                    this.closeEditor();
                } catch (error) {
                    this.error = error?.message || 'Could not save the weigh-in. Try again.';
                } finally {
                    this.saving = false;
                }
            },
        },
        template: `
            <section class="weight-journal" aria-label="Bodyweight">
                <header class="weight-journal__head">
                    <div class="weight-journal__summary">
                        <template v-if="activePoint">
                            <p class="weight-journal__value">{{ kg(activePoint.kg) }} <span>kg</span></p>
                            <p class="weight-journal__meta">
                                {{ label(activePoint.day) }}
                                <template v-if="rangeDelta"> · {{ rangeDelta }} in range</template>
                                <template v-if="visibleReadings.length"> · {{ visibleReadings.length }} {{ visibleReadings.length === 1 ? 'point' : 'points' }}</template>
                            </p>
                        </template>
                        <p v-else class="weight-journal__empty">No bodyweight logged yet.</p>
                    </div>
                    <button v-if="mode === 'view'" type="button" ref="edit" class="weight-journal__action"
                            :disabled="!anchorDay || (today && anchorDay > today) || saving" @click="edit">
                        <i class="ph-light" :class="allReadings.some(r => r.day === anchorDay) ? 'ph-pencil-simple' : 'ph-plus'" aria-hidden="true"></i>
                        {{ allReadings.some(r => r.day === anchorDay) ? 'Edit today' : 'Log weight' }}
                    </button>
                </header>

                <form v-if="mode === 'edit'" class="weight-journal__form" @submit.prevent="store(Number(input))">
                    <label>
                        Date
                        <input type="date" v-model="entryDay" :max="today || anchorDay" :disabled="saving" required>
                    </label>
                    <label>
                        Weight (kg)
                        <input ref="weight" type="number" inputmode="decimal" required min="0.01" max="1000" step="0.01"
                               v-model="input" :disabled="saving">
                    </label>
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
                        <button type="button" ref="keep" :disabled="saving" @click="mode = 'edit'">Keep</button>
                        <button type="button" class="weight-journal__remove" :disabled="saving" @click="store(null)">Remove</button>
                    </div>
                </div>

                <p v-if="error" class="weight-journal__error" role="alert">{{ error }}</p>
                <span class="weight-journal__sr" role="status">{{ message }}</span>

                <div v-if="mode === 'view'" class="weight-journal__chart-area">
                    <div class="weight-journal__controls">
                        <div class="weight-journal__ranges" role="group" aria-label="Bodyweight date range">
                            <button v-for="item in ranges" :key="item.key" type="button"
                                    :aria-pressed="range === item.key"
                                    @click="selectRange(item.key)">{{ item.label }}</button>
                        </div>
                        <div v-if="range === 'CUSTOM'" class="weight-journal__custom">
                            <label>From <input type="date" v-model="customStart" :max="customEnd || anchorDay"></label>
                            <label>To <input type="date" v-model="customEnd" :min="customStart" :max="today || anchorDay"></label>
                        </div>
                    </div>

                    <div v-if="chart" class="weight-chart">
                        <svg :viewBox="'0 0 ' + chart.width + ' ' + chart.height" class="weight-chart__svg" role="img"
                             aria-label="Bodyweight chart over selected dates">
                            <line :x1="chart.padLeft" :x2="chart.rightEdge" :y1="chart.yTop" :y2="chart.yTop" class="weight-chart__grid"/>
                            <line :x1="chart.padLeft" :x2="chart.rightEdge" :y1="chart.yMidPx" :y2="chart.yMidPx" class="weight-chart__grid weight-chart__grid--mid"/>
                            <line :x1="chart.padLeft" :x2="chart.rightEdge" :y1="chart.yBot" :y2="chart.yBot" class="weight-chart__axis-line"/>

                            <text v-for="(yl, idx) in chart.yLabels" :key="'y-' + idx"
                                  :x="chart.padLeft - 8" :y="yl.y" text-anchor="end" class="weight-chart__label">{{ yl.text }}</text>
                            <text v-for="(xl, idx) in chart.xLabels" :key="'x-' + idx"
                                  :x="xl.x" :y="chart.height - 6" :text-anchor="xl.anchor" class="weight-chart__label">{{ xl.text }}</text>

                            <path v-if="chart.points.length > 1" :d="chart.path" fill="none" class="weight-chart__line"/>

                            <g v-for="point in chart.points" :key="point.day" class="weight-chart__point-group"
                               tabindex="0" :aria-label="point.label"
                               @mouseenter="hoveredPoint = point" @mouseleave="hoveredPoint = null"
                               @focus="hoveredPoint = point" @blur="hoveredPoint = null">
                                <title>{{ point.label }}</title>
                                <circle :cx="point.x" :cy="point.y" r="11" fill="transparent"/>
                                <circle :cx="point.x" :cy="point.y"
                                        :r="activePoint && activePoint.day === point.day ? 4.5 : 3.2"
                                        class="weight-chart__dot"
                                        :class="{ 'is-active': activePoint && activePoint.day === point.day }"/>
                            </g>
                        </svg>
                    </div>
                    <p v-else class="weight-journal__empty">No readings logged in this date range.</p>
                </div>
            </section>`,
    };
})();
