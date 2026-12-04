const archiveMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

window.ArchiveProgress = {
    props: ['api', 'tasks', 'day'],
    data() {
        return { report: null, error: '', requestId: 0, months: archiveMonths };
    },
    watch: {
        tasks: 'load',
        day: 'load',
    },
    created() { this.load(); },
    computed: {
        gap() { return this.report.year_count - this.report.day; },
        low() { return this.report.actual[0][1]; },
        high() { return Math.max(this.low + 1, this.report.level, this.report.goal_level); },
        middle() { return Math.floor((this.low + this.high) / 2); },
        ticks() { return [...new Set([this.high, this.middle, this.low])]; },
        monthMax() { return Math.max(1, ...this.report.monthly); },
    },
    methods: {
        async load() {
            const id = ++this.requestId;
            this.error = '';
            try {
                const result = await this.api('/api/archive/progress', 'GET', null, { showAlert: false });
                if (id === this.requestId) this.report = result;
            } catch {
                if (id === this.requestId) this.error = 'Task progress could not be loaded.';
            }
        },
        x(day) { return 1000 * day / this.report.days; },
        y(level) { return 158 - 150 * (level - this.low) / (this.high - this.low); },
        steps(points, end) {
            let path = 'M 0 ' + this.y(points[0][1]);
            for (const [day, level] of points.slice(1)) path += ' H ' + this.x(day) + ' V ' + this.y(level);
            return path + ' H ' + this.x(end);
        },
    },
    template: `
    <section class="archive-progress" aria-label="Task progression">
        <p v-if="error" role="alert">{{ error }} <button class="race-secondary" @click="load">Retry</button></p>
        <p v-else-if="!report" role="status">Loading progress…</p>
        <template v-else>
            <header class="ap-stats">
                <div><h4>Current level</h4><strong>{{ report.level }}</strong>
                    <p>{{ report.xp.toLocaleString() }} XP · {{ report.next_tasks }} more {{ report.next_tasks === 1 ? 'task' : 'tasks' }} to level {{ report.level + 1 }}</p></div>
                <div><h4>Tasks in {{ report.year }}</h4><strong>{{ report.year_count }}</strong>
                    <p>{{ report.total }} completed all time</p></div>
                <div><h4>Today's pace level</h4><strong>{{ report.pace_level }}</strong>
                    <p>{{ gap === 0 ? 'On pace' : Math.abs(gap) + (Math.abs(gap) === 1 ? ' task ' : ' tasks ') + (gap > 0 ? 'ahead of pace' : 'behind pace') }}</p></div>
            </header>
            <figure class="ap-figure">
                <figcaption><h4>Level race · {{ report.year }}</h4><p>One task per day sets a December finish at level {{ report.goal_level }}.</p></figcaption>
                <div class="ap-legend"><span><i></i>Your level</span><span><i></i>Year pace</span></div>
                <div class="ap-chart" role="img" :aria-label="'Level ' + report.level + ' today. Pace level ' + report.pace_level + '. Year-end goal level ' + report.goal_level + '.'">
                    <div class="ap-plot">
                        <div v-for="tick in ticks" :key="tick" class="ap-grid" :style="{top:y(tick)/168*100+'%'}"><b>{{ tick }}</b></div>
                        <svg viewBox="0 0 1000 168" preserveAspectRatio="none" aria-hidden="true">
                            <path class="ap-pace" :d="steps(report.pace, report.days)"/>
                            <path class="ap-actual" :d="steps(report.actual, report.day)"/>
                        </svg>
                        <span class="ap-marker" :style="{left:x(report.day)/10+'%',top:y(report.level)/168*100+'%'}"></span>
                    </div>
                    <div class="ap-axis"><span>Jan 1</span><span>Jul 1</span><span>Dec 31</span></div>
                </div>
            </figure>
            <figure class="ap-figure">
                <figcaption><h4>Monthly completions</h4></figcaption>
                <ol class="ap-months"><li v-for="(name, i) in months" :key="name"
                    :aria-label="name + ': ' + (i < report.month ? report.monthly[i] + ' tasks' : 'upcoming')">
                    <div class="ap-column"><div v-if="i < report.month" class="ap-bar" :style="{height:report.monthly[i]/monthMax*100+'%'}"><b>{{ report.monthly[i] }}</b></div></div>
                    <span>{{ name }}</span>
                </li></ol>
            </figure>
            <p class="ap-note">Each dated parent-task completion earns {{ report.xp_per_task }} XP. Repeat completions count individually. Undoing a completion removes its XP.</p>
        </template>
    </section>`,
};
