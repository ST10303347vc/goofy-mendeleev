(() => {
    const api = '/api/health/briefing';
    const preference = 'goofy-health-briefing-voice';
    const dates = new Intl.DateTimeFormat('en-US', { month: 'short', day: 'numeric', timeZone: 'UTC' });

    function preferredVoice() {
        try {
            const value = localStorage.getItem(preference);
            if (['archivist', 'iron', 'morgan', 'bane'].includes(value)) return value;
        } catch {}
        return 'archivist';
    }

    async function checked(response) {
        if (response.ok) return response;
        const data = await response.json().catch(() => ({}));
        const error = new Error(data.error || 'The local briefing service returned an error (' + response.status + ').');
        error.status = response.status;
        throw error;
    }

    window.HealthBriefing = {
        props: ['training'],
        emits: ['locked'],
        data() {
            return {
                voice: preferredVoice(), voices: [], briefing: null, audioUrl: '',
                pending: '', status: '', error: '', controller: null, refreshQueued: false,
            };
        },
        computed: {
            chosen() { return this.voices.find(item => item.id === this.voice); },
            needsReference() { return this.chosen?.reference_required && !this.chosen.configured; },
            available() {
                return Boolean(this.briefing && this.chosen
                    && (!this.chosen.reference_required || (this.briefing.engine_ready && !this.needsReference)));
            },
            dateLabel() {
                const time = Date.parse(this.briefing?.day + 'T00:00:00Z');
                return Number.isFinite(time) ? dates.format(time) : '';
            },
        },
        mounted() { this.refresh(); },
        watch: {
            training() {
                if (this.pending) this.refreshQueued = true;
                else this.refresh();
            },
        },
        beforeUnmount() {
            this.controller?.abort();
            this.clearAudio();
        },
        methods: {
            clearAudio() {
                if (!this.audioUrl) return;
                this.$refs.player?.pause();
                URL.revokeObjectURL(this.audioUrl);
                this.audioUrl = '';
            },
            async request(operation, task) {
                if (this.pending) return;
                const controller = new AbortController();
                this.controller = controller;
                this.pending = operation;
                this.error = '';
                this.status = '';
                try {
                    await task(controller.signal);
                } catch (error) {
                    if (controller.signal.aborted) return;
                    if (error.status === 423) this.$emit('locked');
                    else this.error = error?.message || 'Could not reach the local briefing service.';
                } finally {
                    if (!controller.signal.aborted) {
                        this.pending = '';
                        if (this.refreshQueued) {
                            this.refreshQueued = false;
                            this.refresh();
                        }
                    }
                }
            },
            async load(signal) {
                const response = await checked(await fetch(api + '?voice=' + encodeURIComponent(this.voice), { signal, cache: 'no-store' }));
                const data = await response.json();
                if (signal.aborted) return;
                if (!Array.isArray(data.voices) || typeof data.transcript !== 'string' || data.voice !== this.voice) {
                    throw new Error('Could not load this voice’s briefing. Refresh to try again.');
                }
                if (this.briefing?.transcript !== data.transcript || this.briefing?.day !== data.day) this.clearAudio();
                this.voices = data.voices;
                this.briefing = data;
            },
            refresh() { return this.request('loading', signal => this.load(signal)); },
            changeVoice(event) {
                this.voice = event.target.value;
                try { localStorage.setItem(preference, this.voice); } catch {}
                this.clearAudio();
                this.briefing = null;
                return this.refresh();
            },
            async upload(event) {
                const file = event.target.files?.[0];
                event.target.value = '';
                if (!file || !this.chosen?.reference_required || this.pending) return;
                if (!/\.wav$/i.test(file.name)) {
                    this.status = '';
                    this.error = 'Choose a WAV file for the voice reference.';
                    return;
                }
                if (file.size > 16 * 1024 * 1024) {
                    this.status = '';
                    this.error = 'Choose a WAV file of 16 MB or less.';
                    return;
                }
                await this.request('uploading', async signal => {
                    const body = new FormData();
                    body.append('reference', file);
                    await checked(await fetch(api + '/voices/' + encodeURIComponent(this.voice), { method: 'PUT', body, signal }));
                    if (signal.aborted) return;
                    this.clearAudio();
                    await this.load(signal);
                    if (!signal.aborted) this.status = 'Reference saved for ' + this.chosen.label + '.';
                });
            },
            generate() {
                if (!this.available) return;
                return this.request('generating', async signal => {
                    await this.load(signal);
                    if (signal.aborted || !this.available) return;
                    this.$refs.player?.pause();
                    const response = await checked(await fetch(api + '/audio', {
                        method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ voice: this.voice }), signal,
                    }));
                    if (response.headers.get('Content-Type')?.includes('application/json')) {
                        const data = await response.json();
                        throw new Error(data.error || 'The speech engine did not return audio.');
                    }
                    const audio = await response.blob();
                    if (signal.aborted) return;
                    const header = await audio.slice(0, 12).text();
                    if (signal.aborted) return;
                    if (!header.startsWith('RIFF') || !header.endsWith('WAVE')) throw new Error('The speech engine did not return a playable WAV. Try again.');
                    this.clearAudio();
                    this.audioUrl = URL.createObjectURL(audio);
                    await this.$nextTick();
                    if (signal.aborted) return;
                    try {
                        await this.$refs.player.play();
                        this.status = 'Briefing ready.';
                    } catch {
                        if (!signal.aborted) this.status = 'Audio ready. Press play to listen.';
                    }
                });
            },
        },
        template: `
            <section class="health-briefing" aria-label="Daily voice briefing">
                <header class="health-briefing__header">
                    <div><h2>Daily voice briefing</h2><p v-if="dateLabel">Today · {{ dateLabel }}</p></div>
                    <button type="button" class="health-briefing__refresh" aria-label="Refresh today’s briefing"
                            :disabled="!!pending" @click="refresh"><i class="ph-light ph-arrow-clockwise" aria-hidden="true"></i> Refresh</button>
                </header>
                <div class="health-briefing__body">
                    <p v-if="briefing?.transcript" class="health-briefing__decision">{{ briefing.transcript }}</p>
                    <div v-if="voices.length" class="health-briefing__controls">
                        <label class="health-briefing__voice">Voice
                            <select :value="voice" :disabled="!!pending" @change="changeVoice">
                                <option v-for="item in voices" :key="item.id" :value="item.id">{{ item.label }}</option>
                            </select>
                        </label>
                        <button class="health-briefing__generate" type="button" :disabled="!!pending || !available" @click="generate">
                            <i class="ph-light ph-play" aria-hidden="true"></i>
                            {{ pending === 'generating' ? 'Generating audio…' : audioUrl ? 'Generate again' : 'Generate & play' }}
                        </button>
                    </div>
                    <div v-if="chosen?.reference_required" class="health-briefing__reference">
                        <p><strong>{{ chosen.label }} reference</strong> · {{ chosen.configured ? 'Saved locally' : 'File needed' }}</p>
                        <p>Choose 10–20 seconds of one speaker without background music. PCM WAV files must be longer than 5 seconds and at most 60 seconds, up to 16 MB.</p>
                        <label class="health-briefing__upload">
                            <i class="ph-light ph-upload-simple" aria-hidden="true"></i>
                            {{ chosen.configured ? 'Replace WAV reference' : 'Add WAV reference' }}
                            <input type="file" accept=".wav,audio/wav,audio/x-wav" :disabled="!!pending" @change="upload">
                        </label>
                    </div>
                    <p v-if="chosen?.reference_required && briefing && !briefing.engine_ready" class="health-briefing__notice">{{ briefing.engine_message || 'The local Chatterbox speech engine is unavailable. Set it up on this device and refresh.' }}</p>
                    <p v-if="error" class="health-briefing__error" role="alert">{{ error }}</p>
                    <p class="health-briefing__status" role="status">{{ pending === 'loading' ? 'Loading briefing…' : pending === 'uploading' ? 'Saving voice reference…' : pending === 'generating' ? 'Rendering audio locally…' : status }}</p>
                    <div v-if="audioUrl" class="health-briefing__player">
                        <audio ref="player" :src="audioUrl" controls aria-label="Daily voice briefing playback"></audio>
                        <a :href="audioUrl" :download="'health-briefing-' + briefing.day + '-' + voice + '.wav'">Download WAV</a>
                    </div>
                    <details v-for="session in briefing?.prescriptions || []" :key="session.title" class="health-briefing__prescription">
                        <summary>{{ session.title }} · full prescription</summary>
                        <ol><li v-for="row in session.rows" :key="row.id">
                            <strong>{{ row.title }}</strong> · {{ row.sets }} × {{ row.reps }} · {{ row.rest }} rest · {{ row.rir }}{{ row.rir_min != null ? ' RIR' : '' }}
                            <span v-for="alt in row.alternatives" :key="alt.id"> · or {{ alt.title }} ({{ alt.reps }})</span>
                        </li></ol>
                        <div v-if="session.fallback?.length"><h3>{{ session.title.startsWith('Workout ') ? 'Reduced session' : '25–35 minute fallback' }}</h3>
                            <ul><li v-for="row in session.fallback" :key="row.id">{{ row.title }} · {{ row.sets }}{{ row.sets_max > row.sets ? '–' + row.sets_max : '' }} × {{ row.reps }}</li></ul>
                        </div>
                    </details>
                </div>
            </section>`,
    };
})();
