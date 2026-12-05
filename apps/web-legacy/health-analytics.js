(() => {
    const dayMs = 24 * 60 * 60 * 1000;
    const shortDate = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });
    const weekday = new Intl.DateTimeFormat('en-US', { weekday: 'short', timeZone: 'UTC' });
    const number = new Intl.NumberFormat('en-US');
    const muscles = window.HealthBodyMap.muscleLabels;

    function summarize(entries, day, period, exercises) {
        const end = Date.parse(day + 'T00:00:00Z');
        if (!Number.isFinite(end)) return null;

        const start = end - (period - 1) * dayMs;
        const bucketSize = period === 28 ? 7 : 1;
        const buckets = Array.from({ length: period / bucketSize }, (_, index) => {
            const first = start + index * bucketSize * dayMs;
            const last = first + (bucketSize - 1) * dayMs;
            const dates = bucketSize === 1
                ? shortDate.format(first)
                : shortDate.format(first) + ' – ' + shortDate.format(last);
            return {
                dates,
                label: bucketSize === 1 ? weekday.format(first) : shortDate.format(first),
                completed: 0, skipped: 0, minutes: 0, timed: 0, untimed: 0,
            };
        });

        const active = new Set();
        const coverage = new Map();
        const catalog = new Map(exercises.map(exercise => [exercise.id, exercise]));
        let reps = 0;
        let counted = 0;
        for (const entry of entries) {
            const time = Date.parse(entry.day + 'T00:00:00Z');
            const bucket = buckets[Math.floor((time - start) / dayMs / bucketSize)];
            if (!bucket) continue;
            if (entry.status === 'skipped') {
                bucket.skipped++;
                continue;
            }
            if (entry.status !== 'completed') continue;
            bucket.completed++;
            active.add(entry.day);
            for (const group of window.HealthBodyMap.trainedGroups(entry, catalog)) {
                if (Object.hasOwn(muscles, group)) coverage.set(group, (coverage.get(group) || 0) + 1);
            }
            if (Number.isFinite(entry.reps) && entry.reps > 0) {
                reps += entry.reps;
                counted++;
            }
            if (entry.category === 'conditioning' || entry.category === 'boxing') {
                if (Number.isFinite(entry.minutes) && entry.minutes > 0) {
                    bucket.minutes += entry.minutes;
                    bucket.timed++;
                } else {
                    bucket.untimed++;
                }
            }
        }

        const total = field => buckets.reduce((sum, bucket) => sum + bucket[field], 0);
        return {
            buckets,
            dates: shortDate.format(start) + ' – ' + shortDate.format(end),
            active: active.size, completed: total('completed'), skipped: total('skipped'),
            minutes: total('minutes'), timed: total('timed'), untimed: total('untimed'), reps, counted,
            coverage: [...coverage].map(([key, count]) => ({ key, label: muscles[key], count }))
                .sort((a, b) => b.count - a.count || a.label.localeCompare(b.label)),
        };
    }

    window.HealthAnalytics = {
        props: {
            entries: { type: Array, default: () => [] },
            exercises: { type: Array, default: () => [] },
            day: { type: String, default: null },
            selectedMuscle: { type: String, default: '' },
        },
        emits: ['select-muscle'],
        data() {
            return { period: 7, metric: 'activity' };
        },
        computed: {
            summary() { return summarize(this.entries, this.day, this.period, this.exercises); },
            chart() {
                if (!this.summary) return [];
                const activity = this.metric === 'activity';
                const buckets = this.summary.buckets;
                const scale = Math.max(1, ...buckets.map(b => activity ? b.completed + b.skipped : b.minutes));
                return buckets.map(bucket => {
                    const value = activity ? bucket.completed + bucket.skipped : bucket.minutes;
                    const missing = !activity && !bucket.timed && bucket.untimed > 0;
                    let description = bucket.dates + ', ';
                    if (activity) {
                        description += bucket.completed + ' completed, ' + bucket.skipped + ' skipped';
                    } else {
                        description += bucket.minutes + ' recorded minutes';
                        if (bucket.untimed) description += ', ' + this.quantity(bucket.untimed, 'activity', 'activities') + ' without a duration';
                    }
                    return {
                        ...bucket, description,
                        value: missing ? '—' : number.format(value),
                        completedHeight: ((activity ? bucket.completed : bucket.minutes) / scale * 100) + '%',
                        skippedHeight: ((activity ? bucket.skipped : 0) / scale * 100) + '%',
                    };
                });
            },
        },
        methods: {
            format: value => number.format(value),
            quantity(value, one, many) { return number.format(value) + ' ' + (value === 1 ? one : many); },
        },
        template: `
            <section class="health-trends" aria-label="Training trends">
                <header class="health-trends__header">
                    <div>
                        <h3>Training trends</h3>
                        <p v-if="summary">{{ summary.dates }}</p>
                    </div>
                    <div class="health-trends__period" role="group" aria-label="Training trend period">
                        <button v-for="days in [7, 28]" :key="days" type="button" :aria-pressed="period === days"
                                @click="period = days">{{ days }} days</button>
                    </div>
                </header>
                <div v-if="summary" class="health-trends__content">
                    <div class="health-trends__plot">
                        <div class="health-trends__chart-head">
                            <label class="health-trends__metric">
                                <select v-model="metric" aria-label="Chart metric">
                                    <option value="activity">Workout activity</option>
                                    <option value="endurance">Endurance minutes</option>
                                </select>
                                <i class="ph-light ph-caret-down" aria-hidden="true"></i>
                            </label>
                            <span class="health-trends__interval">{{ period === 7 ? 'By day' : 'By week' }}</span>
                        </div>
                        <ul class="health-trends__chart" :aria-label="metric === 'activity' ? 'Workout counts' : 'Recorded endurance minutes'">
                            <li v-for="bucket in chart" :key="bucket.dates" :title="bucket.description">
                                <span class="health-trends__sr">{{ bucket.description }}</span>
                                <div class="health-trends__bar" aria-hidden="true">
                                    <i class="health-trends__bar-done" :style="{height: bucket.completedHeight}"></i>
                                    <i class="health-trends__bar-skip" :style="{height: bucket.skippedHeight}"></i>
                                    <span>{{ bucket.value }}</span>
                                </div>
                                <span class="health-trends__axis" aria-hidden="true">{{ bucket.label }}</span>
                            </li>
                        </ul>
                        <div class="health-trends__legend" v-if="metric === 'activity'">
                            <span><i class="health-trends__swatch-done"></i>{{ format(summary.completed) }} completed</span>
                            <span><i class="health-trends__swatch-skip"></i>{{ format(summary.skipped) }} skipped</span>
                        </div>
                        <div class="health-trends__legend" v-else>
                            <span><i class="health-trends__swatch-done"></i>Recorded boxing &amp; conditioning minutes</span>
                        </div>
                    </div>
                    <div class="health-trends__details">
                        <dl class="health-trends__totals">
                            <div>
                                <dt>Active days</dt>
                                <dd>{{ summary.active }}<small> / {{ period }}</small></dd>
                                <dd class="health-trends__hint">Days with a completed activity</dd>
                            </div>
                            <div>
                                <dt>Endurance</dt>
                                <dd>{{ summary.timed ? format(summary.minutes) : '—' }}<small v-if="summary.timed"> min</small></dd>
                                <dd class="health-trends__hint" v-if="summary.untimed">{{ quantity(summary.untimed, 'activity', 'activities') }} without a duration</dd>
                                <dd class="health-trends__hint" v-else>Recorded boxing &amp; conditioning time</dd>
                            </div>
                            <div>
                                <dt>Logged reps</dt>
                                <dd>{{ summary.counted ? format(summary.reps) : '—' }}</dd>
                                <dd class="health-trends__hint">{{ summary.counted ? 'Across ' + quantity(summary.counted, 'activity', 'activities') : 'No reps recorded' }}</dd>
                            </div>
                        </dl>
                        <details class="health-trends__coverage" open>
                            <summary>
                                <span>Muscle coverage</span>
                                <span>{{ quantity(summary.coverage.length, 'group', 'groups') }} <i class="ph-light ph-caret-down" aria-hidden="true"></i></span>
                            </summary>
                            <p v-if="summary.coverage.length">Completed activities per muscle group</p>
                            <ul v-if="summary.coverage.length">
                                <li v-for="group in summary.coverage" :key="group.key">
                                    <button type="button" class="health-trends__muscle-pill"
                                        :aria-pressed="selectedMuscle === group.key"
                                        @click="$emit('select-muscle', group.key)">{{ group.label }} <b>{{ group.count }}</b></button>
                                </li>
                            </ul>
                            <p v-else>No completed activity has a recorded muscle group in this period.</p>
                        </details>
                    </div>
                </div>
                <p v-else class="health-trends__loading">Loading workout history…</p>
            </section>`,
    };
})();
