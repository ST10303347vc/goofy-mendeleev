const windowsHost = !window.goofyNativeTheme && (
    navigator.userAgentData?.platform === 'Windows' || /Windows/.test(navigator.userAgent)
);
const displayStorageKey = 'goofy-windows-display';
const displayDateFormat = new Intl.DateTimeFormat(undefined, { weekday: 'long', month: 'long', day: 'numeric' });
const displayClockFormat = new Intl.DateTimeFormat(undefined, { hour: '2-digit', minute: '2-digit', hourCycle: 'h23' });

function setNativeProgressFullscreen(enabled) {
    if (document.documentElement.dataset.desktop !== 'windows' || !window.chrome?.webview) return false;
    window.chrome.webview.postMessage(enabled ? 'progress-fullscreen-on' : 'progress-fullscreen-off');
    return true;
}

async function displayRequest(path, body) {
    const response = await fetch(path, {
        method: body === undefined ? 'GET' : 'POST',
        headers: body === undefined ? {} : { 'Content-Type': 'application/json' },
        body: body === undefined ? undefined : JSON.stringify(body),
        cache: 'no-store', signal: AbortSignal.timeout(10000),
    });
    const data = await response.json();
    if (!response.ok) throw new Error(data.error || 'The local server could not complete the request.');
    return data;
}

async function verifyWithHello(action) {
    const path = '/api/hello/' + action;
    const options = await displayRequest(path + '/options', {});
    const credential = action === 'enroll'
        ? await navigator.credentials.create({ publicKey: PublicKeyCredential.parseCreationOptionsFromJSON(options) })
        : await navigator.credentials.get({ publicKey: PublicKeyCredential.parseRequestOptionsFromJSON(options) });
    return displayRequest(path + '/verify', credential.toJSON());
}

const windowsDisplay = {
    data() {
        return {
            isWindows: windowsHost, displayStarting: windowsHost, displayOpen: false,
            helloBusy: false, displayMessage: '', displayTotals: null, health: null,
            displayPoll: null, pollGeneration: 0,
        };
    },
    computed: {
        displayTime() { return displayClockFormat.format(this.clockMinute * 60000); },
        displayDate() { return displayDateFormat.format(this.clockMinute * 60000); },
    },
    mounted() {
        if (!this.isWindows) return;
        document.addEventListener('keydown', this.windowsShortcut);
        document.addEventListener('visibilitychange', this.windowsVisibility);
        window.addEventListener('focus', this.checkWindowsLock);
        window.addEventListener('storage', this.windowsStorage);
    },
    beforeUnmount() {
        this.stopDisplayPoll();
        document.removeEventListener('keydown', this.windowsShortcut);
        document.removeEventListener('visibilitychange', this.windowsVisibility);
        window.removeEventListener('focus', this.checkWindowsLock);
        window.removeEventListener('storage', this.windowsStorage);
    },
    methods: {
        async startWindowsView() {
            try {
                const status = await displayRequest('/api/hello/status');
                if (status.enabled && location.origin !== status.local_origin) {
                    location.replace(status.local_origin + location.pathname + location.search);
                    return;
                }
                let remembered = false;
                try { remembered = localStorage.getItem(displayStorageKey) === '1'; } catch {}
                if (!status.unlocked || remembered) this.showDisplay();
                else await this.refreshDashboard();
            } catch {
                this.showDisplay();
                this.displayMessage = 'Tracker connection unavailable.';
            } finally { this.displayStarting = false; }
        },
        windowsShortcut(event) {
            if (event.repeat || event.defaultPrevented || !event.ctrlKey || !event.shiftKey || event.altKey || event.metaKey) return;
            if (event.code === 'KeyL') {
                event.preventDefault();
                if (this.displayOpen) this.leaveWindowsDisplay();
                else this.enterWindowsDisplay(event);
            } else if (event.code === 'KeyH' && !this.displayOpen && !this.modal) {
                event.preventDefault();
                this.configureHello();
            }
        },
        async configureHello() {
            if (this.helloBusy || this.displayStarting) return;
            this.helloBusy = true;
            try {
                const status = await displayRequest('/api/hello/status');
                if (!status.supported || !window.PublicKeyCredential?.parseCreationOptionsFromJSON) {
                    throw new Error('Open the Windows desktop launcher in a current version of Edge to configure Windows Hello.');
                }
                if (status.enabled) {
                    if (confirm('Turn off Windows Hello for this tracker?')) await displayRequest('/api/hello/disable', {});
                } else {
                    if (!await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable()) {
                        throw new Error('Set up Windows Hello on this device to use it with the tracker.');
                    }
                    await verifyWithHello('enroll');
                    alert('Windows Hello is enabled for this tracker.');
                }
            } catch (error) {
                if (error.name !== 'NotAllowedError') alert(error.message);
            } finally { this.helloBusy = false; }
        },
        showDisplay() {
            if (this.displayOpen) return;
            this.modal = null;
            this.modalTrigger = null;
            this.selectedTask = null;
            this.missionMenuOpen = false;
            this.displayOpen = true;
            this.syncClock();
            this.displayMessage = '';
            this.$nextTick(() => this.$refs.displayClock?.focus({ preventScroll: true }));
            this.pollDisplay();
        },
        async enterWindowsDisplay(event) {
            if (!this.isWindows) return;
            event.preventDefault();
            if (this.helloBusy || this.displayStarting || this.displayOpen) return;
            this.helloBusy = true;
            this.showDisplay();
            if (!setNativeProgressFullscreen(true) && !document.fullscreenElement)
                document.documentElement.requestFullscreen?.().catch(() => {});
            try {
                const status = await displayRequest('/api/hello/status');
                if (status.enabled) await displayRequest('/api/hello/lock', {});
                try { localStorage.setItem(displayStorageKey, '1'); } catch {}
            } catch (error) {
                this.displayMessage = 'App lock could not be confirmed. ' + error.message;
            } finally { this.helloBusy = false; }
        },
        async leaveWindowsDisplay() {
            if (this.helloBusy) return;
            this.helloBusy = true;
            this.displayMessage = '';
            try {
                let status = await displayRequest('/api/hello/status');
                if (!status.unlocked) status = await verifyWithHello('unlock');
                if (!status.unlocked) throw new Error('Verification required.');
                const data = await displayRequest('/api/dashboard');
                this.applyDashboard(data);
                this.stopDisplayPoll();
                try { localStorage.removeItem(displayStorageKey); } catch {}
                this.displayOpen = false;
                this.syncClock();
                if (!setNativeProgressFullscreen(false) && document.fullscreenElement)
                    await document.exitFullscreen().catch(() => {});
                this.$nextTick(() => this.$refs.dashboardClock?.focus());
            } catch (error) {
                this.displayMessage = error.name === 'NotAllowedError' ? 'Verification cancelled.' : error.message;
            } finally { this.helloBusy = false; }
        },
        windowsStorage(event) {
            if (event.key === displayStorageKey && event.newValue === '1') this.showDisplay();
        },
        windowsVisibility() {
            if (document.hidden) { this.stopDisplayPoll(); return; }
            if (this.displayOpen) { this.pollDisplay(); return; }
            this.checkWindowsLock();
        },
        async checkWindowsLock() {
            if (document.hidden || this.displayOpen || this.displayStarting || this.helloBusy) return;
            try {
                const status = await displayRequest('/api/hello/status');
                if (!status.unlocked) this.showDisplay();
            } catch { this.showDisplay(); }
        },
        stopDisplayPoll() {
            this.pollGeneration++;
            clearTimeout(this.displayPoll);
        },
        async pollDisplay() {
            this.stopDisplayPoll();
            if (document.hidden || !this.displayOpen) return;
            const generation = this.pollGeneration;
            const [health, progress] = await Promise.allSettled([
                displayRequest('/api/windows-health'), displayRequest('/api/public-progress'),
            ]);
            if (generation !== this.pollGeneration) return;
            this.health = health.status === 'fulfilled' ? health.value : null;
            this.displayTotals = progress.status === 'fulfilled' ? progress.value : null;
            this.displayPoll = setTimeout(this.pollDisplay, 10000);
        },
        formatDiskSpace(bytes) {
            const gib = bytes / 1024 ** 3;
            return gib >= 1024 ? (gib / 1024).toFixed(1) + ' TiB' : Math.round(gib) + ' GiB';
        },
    },
};
