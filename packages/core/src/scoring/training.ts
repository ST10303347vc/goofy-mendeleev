import { DomainError } from '../errors.js';
import { addDaysIso, diffDaysIso, mondayOfIso, weekdayIndex } from '../timezone.js';
import { HEALTH_GOALS } from './quit.js';

export const PLAN_VERSION = 5;
export const MOVEMENT_PROGRESSION_VERSION = 4;
export const MOVEMENT_DAYS_PER_LEVEL = 5;

export const SET_CLASSES = ['warm-up', 'working', 'practice', 'power'] as const;
export const LOAD_CONVENTIONS = [
  'dumbbell_per_hand',
  'barbell_total',
  'single_implement',
  'bodyweight',
] as const;

export interface MovementSpec {
  title: string;
  muscles: string[];
  low: number;
  high: number;
  rest: string;
  convention: string;
  perSide?: boolean;
  unit?: 'reps' | 'seconds';
  alternatives?: string[];
}

export const MOVES: Record<string, MovementSpec> = {
  'goblet-squat': { title: 'Goblet squat', muscles: ['quads', 'glutes', 'core'], low: 8, high: 12, rest: '2–3 min', convention: 'single_implement' },
  'assisted-pull-up': { title: 'Assisted pull-up', muscles: ['back', 'biceps', 'forearms'], low: 4, high: 6, rest: '2–3 min', convention: 'bodyweight' },
  'db-rdl': { title: 'Light dumbbell Romanian deadlift', muscles: ['hamstrings', 'glutes', 'back'], low: 8, high: 10, rest: '2 min', convention: 'dumbbell_per_hand' },
  'supported-split-squat': { title: 'Supported split squat · both feet on floor', muscles: ['quads', 'glutes'], low: 8, high: 12, rest: '90–120 sec after both legs', convention: 'bodyweight', perSide: true },
  'incline-db-press': { title: 'Low-incline dumbbell press', muscles: ['chest', 'triceps', 'shoulders'], low: 8, high: 12, rest: '2 min', convention: 'dumbbell_per_hand' },
  'standing-calf-raise': { title: 'Supported standing calf raise', muscles: ['calves'], low: 10, high: 20, rest: '60–90 sec', convention: 'bodyweight' },
  'db-lateral-raise': { title: 'Dumbbell lateral raise', muscles: ['shoulders'], low: 12, high: 20, rest: '60–90 sec', convention: 'dumbbell_per_hand' },
  'ab-wheel': { title: 'Short-range kneeling ab wheel', muscles: ['core', 'shoulders'], low: 4, high: 8, rest: '60–90 sec', convention: 'bodyweight', alternatives: ['dead-bug'] },
  'dead-bug': { title: 'Dead bug', muscles: ['core'], low: 6, high: 8, rest: '60–90 sec', convention: 'bodyweight', perSide: true },
  'band-hamstring-curl': { title: 'Band hamstring curl', muscles: ['hamstrings'], low: 10, high: 15, rest: '60–90 sec', convention: 'bodyweight', alternatives: ['ankle-weight-curl'] },
  'ankle-weight-curl': { title: 'Supported ankle-weight curl', muscles: ['hamstrings'], low: 10, high: 15, rest: '60–90 sec', convention: 'single_implement', perSide: true },
  'chest-supported-db-row': { title: 'Chest-supported dumbbell row', muscles: ['back', 'biceps', 'forearms'], low: 8, high: 12, rest: '90–120 sec', convention: 'dumbbell_per_hand' },
  'stable-dip': { title: 'Dips on stable supports', muscles: ['chest', 'triceps', 'shoulders'], low: 5, high: 8, rest: '2 min', convention: 'bodyweight', alternatives: ['push-up'] },
  'push-up': { title: 'Push-ups', muscles: ['chest', 'triceps', 'shoulders', 'core'], low: 8, high: 15, rest: '2 min', convention: 'bodyweight' },
  'side-plank': { title: 'Side plank', muscles: ['core', 'shoulders'], low: 15, high: 30, rest: '45–60 sec', convention: 'bodyweight', perSide: true, unit: 'seconds' },
  'db-split-squat': { title: 'Dumbbell split squat', muscles: ['quads', 'glutes'], low: 8, high: 12, rest: '90–120 sec after both legs', convention: 'dumbbell_per_hand', perSide: true },
  'pull-up': { title: 'Pull-up', muscles: ['back', 'biceps', 'forearms'], low: 2, high: 5, rest: '2–3 min', convention: 'bodyweight' },
  'db-bench-press': { title: 'Dumbbell bench press', muscles: ['chest', 'triceps', 'shoulders'], low: 8, high: 12, rest: '2–3 min', convention: 'dumbbell_per_hand', alternatives: ['bench-press'] },
  'bench-press': { title: 'Barbell bench press', muscles: ['chest', 'triceps', 'shoulders'], low: 6, high: 10, rest: '2–3 min', convention: 'barbell_total' },
  'sliding-leg-curl': { title: 'Sliding leg curl', muscles: ['hamstrings'], low: 8, high: 12, rest: '60–90 sec', convention: 'bodyweight' },
  'db-calf-raise': { title: 'Standing dumbbell calf raise', muscles: ['calves'], low: 12, high: 20, rest: '60–90 sec', convention: 'dumbbell_per_hand' },
  'db-hip-thrust': { title: 'Dumbbell hip thrust', muscles: ['glutes', 'hamstrings'], low: 10, high: 15, rest: '90–120 sec', convention: 'single_implement', alternatives: ['glute-bridge'] },
  'glute-bridge': { title: 'Floor glute bridge', muscles: ['glutes', 'hamstrings'], low: 10, high: 15, rest: '90–120 sec', convention: 'bodyweight' },
  'one-arm-db-row': { title: 'Bench-supported one-arm dumbbell row', muscles: ['back', 'biceps', 'forearms'], low: 10, high: 15, rest: '90 sec after both sides', convention: 'dumbbell_per_hand', perSide: true },
};

export interface ExerciseSpec {
  id: string;
  title: string;
  category: string;
  muscle_groups: string[];
}

export const EXERCISES: Record<string, ExerciseSpec> = {
  'push-up': { id: 'push-up', title: 'Push-ups', category: 'strength', muscle_groups: ['chest', 'triceps', 'shoulders', 'core'] },
  burpee: { id: 'burpee', title: 'Burpees', category: 'conditioning', muscle_groups: ['quads', 'glutes', 'calves', 'chest', 'shoulders', 'core'] },
  boxing: { id: 'boxing', title: 'Boxing', category: 'boxing', muscle_groups: ['shoulders', 'triceps', 'core', 'quads', 'calves'] },
  'biceps-curl': { id: 'biceps-curl', title: 'Biceps curls', category: 'strength', muscle_groups: ['biceps', 'forearms'] },
  'triceps-extension': { id: 'triceps-extension', title: 'Triceps extensions', category: 'strength', muscle_groups: ['triceps'] },
  squat: { id: 'squat', title: 'Squats', category: 'strength', muscle_groups: ['quads', 'glutes', 'core'] },
  deadlift: { id: 'deadlift', title: 'Deadlifts', category: 'strength', muscle_groups: ['hamstrings', 'glutes', 'back', 'forearms'] },
  'bench-press': { id: 'bench-press', title: 'Bench press', category: 'strength', muscle_groups: ['chest', 'triceps', 'shoulders'] },
  row: { id: 'row', title: 'Rows', category: 'strength', muscle_groups: ['back', 'biceps', 'forearms'] },
  'pull-up': { id: 'pull-up', title: 'Pull-ups', category: 'strength', muscle_groups: ['back', 'biceps', 'forearms'] },
  'overhead-press': { id: 'overhead-press', title: 'Overhead press', category: 'strength', muscle_groups: ['shoulders', 'triceps'] },
  lunge: { id: 'lunge', title: 'Lunges', category: 'strength', muscle_groups: ['quads', 'glutes'] },
  'calf-raise': { id: 'calf-raise', title: 'Calf raises', category: 'strength', muscle_groups: ['calves'] },
  plank: { id: 'plank', title: 'Plank', category: 'movement', muscle_groups: ['core', 'shoulders'] },
  'jump-rope': { id: 'jump-rope', title: 'Jump rope', category: 'conditioning', muscle_groups: ['calves', 'quads', 'forearms'] },
  'easy-run': { id: 'easy-run', title: 'Easy run', category: 'conditioning', muscle_groups: ['quads', 'calves', 'glutes', 'hamstrings'] },
  'gym-session': { id: 'gym-session', title: 'Gym session', category: 'strength', muscle_groups: [] },
};

for (const [key, move] of Object.entries(MOVES)) {
  if (!EXERCISES[key]) {
    EXERCISES[key] = { id: key, title: move.title, category: 'strength', muscle_groups: move.muscles };
  }
}

export interface TrainingBlock {
  slot: string;
  title: string;
  kind: string;
  steps: string[];
  muscle_groups: string[];
  optional?: boolean;
  exercise_options?: string[];
  prescription?: any[];
  fallback?: any[];
}

export const MORNING_BLOCK: TrainingBlock = {
  slot: 'morning-water',
  title: 'Morning: Water with salt',
  kind: 'reminder',
  steps: [],
  muscle_groups: [],
};

export const CREATINE_BLOCK: TrainingBlock = {
  slot: 'creatine',
  title: 'Creatine',
  kind: 'reminder',
  steps: [],
  muscle_groups: [],
};

export const DAILY_REMINDERS: Record<string, TrainingBlock> = {
  'morning-water': MORNING_BLOCK,
  creatine: CREATINE_BLOCK,
};

const LIFTING_WARMUP = 'Warm up with easy movement and lighter sets before the first lifts.';
const LIFTING_PROGRESSION = [
  'On weighted exercises, finish each set with about two reps left. Rest about two minutes between sets on the bigger lifts.',
  'When you reach the top of the rep range on every weighted set with good form, add the smallest weight increase next time.',
];

export const EXAMPLE_SESSIONS: TrainingBlock[] = [
  {
    slot: 'boxing',
    title: 'Boxing · Full fitness',
    kind: 'session',
    steps: ['Complete your full boxing fitness session.'],
    muscle_groups: EXERCISES['boxing']!.muscle_groups,
  },
  {
    slot: 'strength-a',
    title: 'Muscle gain A · Squat and hinge',
    kind: 'session',
    steps: [
      LIFTING_WARMUP,
      'Start with two work sets per exercise if you’re new to lifting or still tired from Monday’s fitness.',
      'Goblet squat: 3 sets of 8–12',
      'Dumbbell Romanian deadlift: 3 sets of 8–12',
      'Dumbbell bench press: 3 sets of 8–12',
      'Chest-supported dumbbell row: 3 sets of 8–12',
      'Standing calf raise: 2 sets of 12–20',
      'Dumbbell lateral raise: 2 sets of 12–15',
      'Dumbbell biceps curl: 2 sets of 10–15',
      ...LIFTING_PROGRESSION,
    ],
    muscle_groups: ['quads', 'glutes', 'hamstrings', 'calves', 'chest', 'back', 'shoulders', 'biceps'],
  },
  {
    slot: 'boxing',
    title: 'Boxing · Technique',
    kind: 'session',
    steps: ['Technique work with lighter fitness.'],
    muscle_groups: EXERCISES['boxing']!.muscle_groups,
  },
  {
    slot: 'legs-extra',
    title: 'Muscle gain · Short leg session',
    kind: 'session',
    steps: [
      LIFTING_WARMUP,
      'Leg extension: 2 sets of 12–15',
      'Seated leg curl: 2 sets of 12–15',
      'Standing calf raise: 2 sets of 12–20',
      'Leave about three reps in reserve. Start with one set each if you’re adding this day for the first time.',
      'If your legs are heavy or Friday sparring is a priority, take an easy walk or rest instead. Log this session only if you lift.',
    ],
    muscle_groups: ['quads', 'hamstrings', 'calves'],
    optional: true,
  },
  {
    slot: 'boxing',
    title: 'Boxing · Sparring',
    kind: 'session',
    steps: ['Sparring with lighter fitness.'],
    muscle_groups: EXERCISES['boxing']!.muscle_groups,
  },
  {
    slot: 'strength-b',
    title: 'Muscle gain B · Leg press and single-leg work',
    kind: 'session',
    steps: [
      LIFTING_WARMUP,
      'Start with two work sets per exercise if you’re new to lifting or still tired from Friday’s sparring.',
      'Leg press: 3 sets of 8–12',
      'Dumbbell split squat: 2 sets of 8–12 per side',
      'Seated leg curl: 3 sets of 10–15',
      'Incline dumbbell press: 3 sets of 8–12',
      'Lat pulldown: 3 sets of 8–12',
      'Cable triceps pressdown: 2 sets of 10–15',
      'Standing calf raise: 3 sets of 12–20',
      'Plank: 2 holds of 20–40 seconds',
      ...LIFTING_PROGRESSION,
    ],
    muscle_groups: ['quads', 'glutes', 'chest', 'back', 'hamstrings', 'triceps', 'calves', 'core'],
  },
  {
    slot: 'recovery',
    title: 'Recovery day',
    kind: 'recovery',
    steps: ['Rest, walk easily, or spend a few minutes on comfortable mobility.'],
    muscle_groups: [],
    optional: true,
  },
];

export const MOVEMENT_TARGETS = [
  'Choose one: 5 easy bodyweight squats, 5 easy push-ups, or a 15-second plank.',
  'Choose one: 6–8 easy bodyweight squats, 6–8 easy push-ups, or a 20-second plank.',
  'Choose one: 8–10 easy bodyweight squats, 8–10 easy push-ups, or a 25–30 second plank.',
] as const;

export function categoryFor(slot: string): string {
  if (slot === 'morning-water' || slot === 'creatine' || slot === 'first-spring' || slot === 'afterglow') {
    return 'reminder';
  }
  if (slot === 'recovery' || slot === 'athlete-recovery') return 'recovery';
  if (slot === 'athlete-run') return 'conditioning';
  if (slot === 'boxing') return 'boxing';
  if (slot.startsWith('strength-') || slot.startsWith('legs-') || slot.startsWith('athlete-lift-')) {
    return 'strength';
  }
  return 'movement';
}

const CUSTOM_NAME_PATTERNS: Array<[string, RegExp]> = [
  ['push-up', /\bpush[ -]?ups?\b/],
  ['burpee', /\bburpees?\b/],
  ['boxing', /\b(?:shadow[ -]?)?boxing\b/],
  ['biceps-curl', /\b(?:(?:biceps?|dumbbell|hammer|bb\/db) )curls?\b/],
  ['triceps-extension', /\btriceps? (?:extensions?|pressdowns?|pushdowns?)\b/],
  ['squat', /\bsquats?\b/],
  ['deadlift', /\b(?:deadlifts?|rdl)\b/],
  ['bench-press', /\bbench(?: press)?\b/],
  ['row', /\brows?\b/],
  ['pull-up', /\bpull[ -]?ups?\b/],
  ['overhead-press', /\b(?:overhead press|ohp)\b/],
  ['lunge', /\blunges?\b/],
  ['calf-raise', /\bcalf raises?\b/],
  ['plank', /\bplanks?\b/],
  ['jump-rope', /\bjump rope\b/],
];

export function namedExerciseDetails(title: string, steps: string[] = []) {
  const combined = [title || '', ...steps.filter(Boolean)].join(' ').toLowerCase();
  const matched = CUSTOM_NAME_PATTERNS
    .filter(([, re]) => re.test(combined))
    .map(([key]) => EXERCISES[key]!);
  const categories = new Set(matched.map((ex) => ex.category));
  const muscleGroups = Array.from(new Set(matched.flatMap((ex) => ex.muscle_groups))).sort();
  return {
    source: 'custom',
    category: categories.size === 1 ? Array.from(categories)[0]! : 'movement',
    steps,
    muscle_groups: muscleGroups,
  };
}

export function validateNumber(
  value: unknown,
  label: string,
  low: number,
  high: number,
  whole = false,
): number | null {
  if (value === null || value === undefined) return null;
  if (typeof value !== 'number' || !Number.isFinite(value) || value < low || value > high) {
    throw new DomainError(`Enter ${label} from ${low} to ${high}.`);
  }
  if (whole && !Number.isInteger(value)) {
    throw new DomainError(`Enter ${label} from ${low} to ${high}.`);
  }
  return value;
}

export function validateShortText(value: unknown, label: string, limit = 500): string {
  if (typeof value !== 'string' || value.trim().length > limit) {
    throw new DomainError(`Enter ${label} in ${limit} characters or fewer.`);
  }
  return value.trim();
}

export function validateActualSet(row: unknown) {
  if (!row || typeof row !== 'object' || Array.isArray(row)) {
    throw new DomainError('Choose an exercise for every recorded set.');
  }
  const r = row as Record<string, unknown>;
  if (typeof r['exercise_id'] !== 'string' || !EXERCISES[r['exercise_id']]) {
    throw new DomainError('Choose an exercise for every recorded set.');
  }
  if (typeof r['set_class'] !== 'string' || !(SET_CLASSES as readonly string[]).includes(r['set_class'])) {
    throw new DomainError('Choose a class for every recorded set.');
  }
  const result: Record<string, unknown> = {
    exercise_id: r['exercise_id'],
    set_class: r['set_class'],
  };
  const convention = r['load_convention'];
  if (convention) {
    if (typeof convention !== 'string' || !(LOAD_CONVENTIONS as readonly string[]).includes(convention)) {
      throw new DomainError('Choose how the load was measured.');
    }
    result['load_convention'] = convention;
  }
  const numericFields: Array<[string, string, number, number, boolean]> = [
    ['load_kg', 'external kg', 0, 1000, false],
    ['reps', 'repetitions', 1, 9999, true],
    ['seconds', 'hold time', 1, 3600, true],
    ['rir', 'reps in reserve', 0, 20, true],
  ];
  for (const [field, label, low, high, whole] of numericFields) {
    if (r[field] !== null && r[field] !== undefined) {
      result[field] = validateNumber(r[field], label, low, high, whole);
    }
  }
  if (convention === 'bodyweight' && Number(result['load_kg'] ?? 0) !== 0) {
    throw new DomainError('Record added resistance using a weighted load convention.');
  }
  for (const [field, limit] of [['variation', 160], ['assistance', 160], ['symptom_note', 500]] as const) {
    if (r[field]) {
      result[field] = validateShortText(r[field], field.replace('_', ' '), limit);
    }
  }
  if (result['reps'] === undefined && result['seconds'] === undefined) {
    throw new DomainError('Enter actual reps or seconds for each set.');
  }
  return result;
}

export function validateWorkoutTracking(data: unknown, prescription: any[] = []) {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new DomainError('Enter workout measurements as an object.');
  }
  const d = data as Record<string, unknown>;
  const tracking: Record<string, any> = {};
  const specs: Array<[string, string, number, number, boolean]> = [
    ['rpe', 'session effort', 0, 10, true],
    ['leg_freshness', 'leg freshness', 1, 5, true],
    ['stamina', 'boxing stamina', 1, 5, true],
    ['distance_km', 'distance in kilometres', 0.001, 1000, false],
    ['duration_seconds', 'session duration in seconds', 1, 86400, true],
  ];
  for (const [field, label, low, high, whole] of specs) {
    if (d[field] !== null && d[field] !== undefined) {
      tracking[field] = validateNumber(d[field], label, low, high, whole);
    }
  }
  if (d['talk_test'] !== null && d['talk_test'] !== undefined) {
    if (typeof d['talk_test'] !== 'boolean') {
      throw new DomainError('Choose a conversation test result.');
    }
    tracking['talk_test'] = d['talk_test'];
  }
  for (const field of ['quality_note', 'symptom_note', 'adjustment'] as const) {
    if (d[field]) {
      tracking[field] = validateShortText(d[field], field.replace('_', ' '));
    }
  }
  const rows = d['sets'] ?? [];
  if (!Array.isArray(rows) || rows.length > 100) {
    throw new DomainError('Enter up to 100 sets per workout.');
  }
  if (rows.length > 0) {
    tracking['sets'] = rows.map((row) => validateActualSet(row));
  }
  const skipped = d['skipped_exercises'] ?? [];
  if (!Array.isArray(skipped) || skipped.some((k) => typeof k !== 'string')) {
    throw new DomainError('Choose skipped exercises from the session plan.');
  }
  if (skipped.length > 0) {
    const planned = new Map(prescription.map((row) => [row.id, row]));
    const performed = new Set(
      ((tracking['sets'] as any[]) || [])
        .filter((s) => s.set_class === 'working')
        .map((s) => s.exercise_id as string),
    );
    for (const key of skipped as string[]) {
      const target = planned.get(key);
      if (!target) {
        throw new DomainError('Choose skipped exercises from the session plan.');
      }
      const variations = [key, ...((target.alternatives || []) as any[]).map((a) => a.id as string)];
      if (variations.some((v) => performed.has(v))) {
        throw new DomainError(`${target.title} already has a working set. Clear its skip or edit the set.`);
      }
    }
    tracking['skipped_exercises'] = Array.from(new Set(skipped as string[]));
  }
  return tracking;
}

export function validateWorkoutDetails(
  data: unknown,
  status: string,
  base: Record<string, any> = {},
  options: readonly string[] = [],
  prescription: any[] = [],
): Record<string, any> {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new DomainError('Enter workout details as an object.');
  }
  const d = data as Record<string, unknown>;
  const details: Record<string, any> = { ...base };
  const selected = d['exercise_id'];
  if (selected !== null && selected !== undefined) {
    if (typeof selected !== 'string' || !options.includes(selected) || !EXERCISES[selected]) {
      throw new DomainError('Choose an exercise from the list.');
    }
    const exercise = EXERCISES[selected]!;
    details['exercise_id'] = exercise.id;
    details['exercise_title'] = exercise.title;
    details['category'] = exercise.category;
    details['muscle_groups'] = exercise.muscle_groups;
  } else if (options.length > 0 && 'exercise_id' in d && status === 'skipped') {
    delete details['exercise_id'];
    delete details['exercise_title'];
    delete details['category'];
    delete details['muscle_groups'];
  }

  for (const [field, max] of [['minutes', 1440], ['reps', 9999]] as const) {
    if (status === 'skipped') {
      delete details[field];
    } else if (field in d) {
      const val = d[field];
      if (val !== null && (typeof val !== 'number' || !Number.isInteger(val) || val < 1 || val > max)) {
        throw new DomainError(`Enter a whole number from 1 to ${max} for ${field}.`);
      }
      details[field] = val;
    }
  }
  if (status === 'skipped') {
    delete details['tracking'];
    delete details['creatine_grams'];
  } else if ('tracking' in d) {
    details['tracking'] = validateWorkoutTracking(d['tracking'], details['prescription'] || prescription);
  }
  return details;
}

export function validateCheckinDetails(data: unknown): Record<string, unknown> {
  if (!data || typeof data !== 'object' || Array.isArray(data)) {
    throw new DomainError('Enter a recovery check-in.');
  }
  const d = data as Record<string, unknown>;
  const result: Record<string, unknown> = {};
  const specs: Array<[string, string, number, number, boolean]> = [
    ['sleep_hours', 'hours slept', 0, 24, false],
    ['soreness', 'leg soreness', 0, 10, true],
    ['protein_g', 'protein grams', 0, 500, false],
  ];
  for (const [field, label, low, high, whole] of specs) {
    if (d[field] !== null && d[field] !== undefined) {
      result[field] = validateNumber(d[field], label, low, high, whole);
    }
  }
  if (d['symptom_note']) {
    result['symptom_note'] = validateShortText(d['symptom_note'], 'symptoms');
  }
  return result;
}

// --- Athlete Block Computation ---

export const EIGHT_WEEK_START = '2026-11-27';
export const EIGHT_WEEK_LENGTH = 8;
export const EIGHT_WEEK_KEYS = ['athlete_eight_week_start', 'athlete_eight_week_week'] as const;

const LIFT_A: Record<string, [number, number, number, number]> = {
  'goblet-squat': [2, 3, 3, 3],
  'assisted-pull-up': [2, 2, 3, 3],
  'db-rdl': [1, 2, 2, 2],
  'supported-split-squat': [1, 1, 1, 1],
  'incline-db-press': [2, 2, 2, 2],
  'standing-calf-raise': [2, 2, 3, 4],
  'db-lateral-raise': [2, 2, 3, 3],
  'ab-wheel': [1, 1, 1, 2],
};

const LIFT_B: Record<string, [number, number, number, number]> = {
  'assisted-pull-up': [2, 2, 3, 3],
  'supported-split-squat': [1, 2, 2, 2],
  'band-hamstring-curl': [1, 1, 2, 2],
  'chest-supported-db-row': [2, 2, 2, 2],
  'stable-dip': [2, 2, 2, 2],
  'standing-calf-raise': [2, 2, 2, 2],
  'db-lateral-raise': [2, 3, 3, 3],
  'side-plank': [1, 1, 1, 2],
};

const FALLBACK_A = ['goblet-squat', 'assisted-pull-up', 'db-rdl', 'standing-calf-raise', 'db-lateral-raise'];
const FALLBACK_B = ['supported-split-squat', 'assisted-pull-up', 'band-hamstring-curl', 'standing-calf-raise', 'db-lateral-raise'];
const RESERVE = ['3–4', '3', '2–3', '2–3'] as const;
const TRUNK = new Set(['ab-wheel', 'side-plank', 'dead-bug']);
const SATURDAY_LEGS = new Set(['supported-split-squat', 'band-hamstring-curl', 'standing-calf-raise']);
const BOXING_DAYS: Record<number, string> = { 0: 'Boxing · Full fitness', 2: 'Boxing · Technique', 4: 'Boxing · Sparring' };
const BOXING_MUSCLES = ['shoulders', 'triceps', 'core', 'quads', 'calves'];

const FOUR_WEEK_NOTES = [
  'Review recovery before advancing. You can repeat a week. Leave missed lifting sessions behind and keep Thursday for recovery.',
  'When a movement gains a set, keep the last load and the previous week’s reserve. Otherwise, reach the top of the range at the target reserve twice before the smallest balanced increase.',
  'Saturday leg work stays at 3–4 reps in reserve. The first RDL session stays around 4. End trunk sets while form is steady.',
  'With leg freshness below 3/5, halve the next lower-body volume and omit running. At 3/5, hold volume and omit optional running and practice. At 4–5/5, continue as tolerated.',
  'If Friday boxing declines, reduce Tuesday leg work first. If Monday declines, omit Sunday running and reduce Saturday leg work first.',
  'Log dumbbells per hand and barbells as the verified total. Use only stable dip supports, and use push-ups until stability is confirmed.',
  'Salt Rune is off by default. For prolonged sessions with heavy sweating, electrolyte needs are individual; use the product label.',
];

const EIGHT_WEEK_LIFTS: Record<'a' | 'b', string[]> = {
  a: ['db-split-squat', 'pull-up', 'db-bench-press', 'band-hamstring-curl', 'stable-dip', 'db-calf-raise', 'ab-wheel'],
  b: ['goblet-squat', 'pull-up', 'db-hip-thrust', 'one-arm-db-row', 'stable-dip', 'band-hamstring-curl', 'db-calf-raise'],
};

const EIGHT_WEEK_MOVES: Record<string, MovementSpec> = {
  'goblet-squat': { title: 'Goblet squat', muscles: ['quads', 'glutes', 'core'], low: 10, high: 15, rest: '2 min', convention: 'single_implement' },
  'band-hamstring-curl': { title: 'Band hamstring curl', muscles: ['hamstrings'], low: 12, high: 20, rest: '60–90 sec', convention: 'bodyweight', alternatives: ['sliding-leg-curl'] },
  'stable-dip': { title: 'Dip', muscles: ['chest', 'triceps', 'shoulders'], low: 6, high: 10, rest: '2–3 min', convention: 'bodyweight' },
  'ab-wheel': { title: 'Kneeling ab-wheel rollout', muscles: ['core', 'shoulders'], low: 4, high: 6, rest: '90–120 sec', convention: 'bodyweight' },
};

const CIRCUITS: Array<[number, number, number, number]> = [
  [2, 10, 10, 3], [3, 10, 10, 3], [3, 12, 12, 3], [4, 10, 10, 3],
  [2, 10, 10, 3], [5, 9, 9, 3], [5, 10, 10, 3], [5, 10, 10, 4],
];
const RUN_KM = [2.5, 2.5, 2.5, 2.7, 2, 2.7, 2.9, 2.5];
const EIGHT_WEEK_PROGRESS = [
  'Find starting loads with about 3 clean reps in reserve. Begin pull-ups at 2/2/2.',
  'Keep the same sets and add clean reps where earned.',
  'Add a third set to split squats and goblet squats only if leg soreness clears within about 48 hours, boxing footwork is normal, and lifting is stable.',
  'Hold the set count. You may move one split-squat set per leg and one calf set from Tuesday to Wednesday morning at 3–4 RIR.',
  'Easier week. Reduce 3 sets to 2 and 2 sets to 1. Use about 4 reps in reserve and leave the Wednesday microdose out.',
  'Return to the Week 4 volume and loads you tolerated.',
  'Keep the same set count and continue progressing reps or load.',
  'Compare normal leg and bench sets, three pull-up sets, and two dip sets with your starting logs at similar effort. Repeat your 2.5 km route at conversational pace.',
];
const EIGHT_WEEK_NOTES = [
  'Build reps first. After two comparable exposures at the top of the range with the target reserve, use the smallest balanced load increase. Add one total pull-up rep at a time.',
  'Use barbell bench only with appropriate safeties or a competent spotter. Otherwise use dumbbells or floor press.',
  'Repeat the last manageable prescription if your recovery slips. After unusually hard sparring, use the reduced lift and leave out the circuit, or skip the lift if still unrecovered.',
  'Keep Thursday conversational at 2–3/10. Hold distance when adding leg sets. Walk if tired or if boxing already included an equivalent easy run.',
  'From Week 4, except Week 5, an optional Wednesday microdose can replace one Tuesday split-squat set per leg and one calf raise set. Keep 3–4 reps in reserve and drop it if boxing footwork suffers.',
  'Keep a regular wake time and allow roughly 7–9 hours in bed for sleep, adjusting to your needs.',
];
const EIGHT_WEEK_FUEL = [
  'Start with about 250 extra kcal and 120 g of protein each day. Aim for an average weight gain of 0.15–0.30 kg per week once early creatine fluctuations settle.',
  'Compare morning weight averages. After two weeks below about 0.10 kg/week, add 100–150 kcal/day. Above about 0.35–0.40 kg/week for two weeks, especially with rapid waist gain, reduce by 100–150 kcal/day.',
  'Take 3 g creatine monohydrate with breakfast or another reliable meal each day. Record when you start. Early scale gain can include water.',
  'Use plain water for normal sessions. For prolonged, hot or sweaty boxing, a litre with 1.5 g table salt supplies about 590 mg sodium. Add 40 g sugar when you also need carbohydrate during the session.',
];
const EASY_MORNING = [
  'March for 1 minute. Do 8 easy push-ups, 10 bodyweight squats, 12 light band pull-aparts, and gentle ankle and shoulder movement.',
  'Keep at least 5 clean reps in reserve. Use incline push-ups or fewer reps if needed.',
];
const SHORT_MORNING = [
  'Minute 1: march and circle your shoulders.',
  'Minute 2: 10 comfortable squats and 8 easy push-ups.',
  'Minute 3: 12 light band pull-aparts and relaxed movement.',
];

function moveInfo(key: string) {
  const move = MOVES[key]!;
  let reps = move.low !== move.high ? `${move.low}–${move.high}` : String(move.low);
  if (move.unit === 'seconds') reps += ' sec';
  if (move.perSide) reps += '/side';
  return {
    id: key,
    title: move.title,
    reps,
    rep_min: move.low,
    rep_max: move.high,
    per_side: Boolean(move.perSide),
    unit: move.unit || 'reps',
    load_convention: move.convention,
    muscle_groups: move.muscles,
  };
}

function reserveFor(key: string, week: number, saturday: boolean): [string, number | null] {
  if (TRUNK.has(key)) return ['Stop before form breaks', null];
  if (saturday && SATURDAY_LEGS.has(key)) return ['3–4', 3];
  if (key === 'db-rdl' && week === 1) return ['About 4', 4];
  const r = RESERVE[week - 1]!;
  return [r, Number(r[0])];
}

export function liftRows(schedule: Record<string, [number, number, number, number]>, week: number, fallback = false) {
  const saturday = schedule === LIFT_B;
  const selected = fallback ? (saturday ? FALLBACK_B : FALLBACK_A) : Object.keys(schedule);
  return selected.map((key, idx) => {
    const volumes = schedule[key]!;
    const added = !fallback && week > 1 && volumes[week - 1]! > volumes[week - 2]!;
    const [rir, floor] = reserveFor(key, added ? week - 1 : week, saturday);
    const sets = fallback ? [2, 2, 1, 2, 1][idx]! : volumes[week - 1]!;
    return {
      ...moveInfo(key),
      sets,
      sets_max: fallback && key === 'db-lateral-raise' ? 2 : sets,
      rest: MOVES[key]!.rest,
      rir,
      rir_min: floor,
      hold_load: added,
      last_work: null as Record<string, unknown> | null,
      adjustment: null as string | null,
      alternatives: (MOVES[key]!.alternatives || []).map(moveInfo),
    };
  });
}

export interface PastExerciseSession {
  day: string;
  sets: any[];
  symptoms: boolean;
}

function compareWork(row: any, sessions: PastExerciseSession[], freshness: number | null) {
  row.last_work = null;
  row.adjustment = null;
  if (sessions.length === 0) return;
  const latest = sessions[0]!;
  const sample = latest.sets[latest.sets.length - 1];
  const lastWork: Record<string, unknown> = { day: latest.day };
  for (const key of ['load_kg', 'load_convention', 'variation', 'assistance', 'reps', 'seconds', 'rir']) {
    if (sample[key] !== undefined) lastWork[key] = sample[key];
  }
  row.last_work = lastWork;
  if (latest.symptoms) {
    row.adjustment = 'Review the symptom note from the last session before repeating or increasing this movement.';
    return;
  }
  if (row.hold_load || (freshness !== null && freshness <= 3)) {
    row.adjustment = 'Hold the previous load and assistance.';
    return;
  }
  if (sessions.length < 2 || row.rir_min === null || sessions.some((s) => s.symptoms)) return;
  const convention = sample.load_convention;
  if (!convention || (convention !== 'bodyweight' && sample.load_kg === undefined)) return;
  if (row.id === 'assisted-pull-up' && !sample.assistance) return;

  const setup = ['load_kg', 'load_convention', 'assistance', 'variation'];
  for (const session of sessions) {
    if (session.sets.length < row.sets) return;
    for (const item of session.sets) {
      if (setup.some((field) => item[field] !== sample[field])) return;
      if ((item[row.unit] ?? 0) < row.rep_max || (item.rir ?? -1) < row.rir_min) return;
    }
  }
  if (row.id === 'assisted-pull-up') {
    row.adjustment = 'Both comparable sessions reached the top of the range. Try slightly less assistance if clean reps remain.';
  } else if (convention === 'bodyweight') {
    row.adjustment = 'Both comparable sessions reached the top of the range. Keep the variation steady and review the next step.';
  } else {
    row.adjustment = 'Both comparable sessions reached the top of the range. Try the smallest balanced increase in load.';
  }
}

export function reduceLowerBody(rows: any[]) {
  const lower = rows.filter((r) => (r.muscle_groups as string[]).some((m) => m === 'quads' || m === 'hamstrings' || m === 'calves'));
  const counts = new Map<string, number>(lower.map((r) => [r.id, Math.floor(r.sets / 2)]));
  const target = Math.floor((lower.reduce((acc, r) => acc + r.sets, 0) + 1) / 2);
  for (const row of lower) {
    const sum = Array.from(counts.values()).reduce((a, b) => a + b, 0);
    if (sum >= target) break;
    if (row.sets % 2 === 1) counts.set(row.id, (counts.get(row.id) || 0) + 1);
  }
  return rows.map((r) =>
    counts.has(r.id)
      ? { ...r, planned_sets: r.sets, sets: counts.get(r.id), sets_max: counts.get(r.id), hold_load: true, rir: '3–4', rir_min: 3 }
      : r,
  );
}

export function buildFourWeekPlan(
  dayIso: string,
  startIso: string,
  selectedWeek: number,
  previous: Map<string, PastExerciseSession[]>,
  freshness: number | null,
  nextLift: boolean,
  creatineRestart: string | null,
) {
  const elapsed = Math.max(0, Math.floor(diffDaysIso(startIso, dayIso) / 7) + 1);
  const week = Math.max(1, Math.min(4, selectedWeek, Math.max(1, elapsed)));
  const templates = {
    lift_a: liftRows(LIFT_A, week, false),
    lift_b: liftRows(LIFT_B, week, false),
    fallback_a: liftRows(LIFT_A, week, true),
    fallback_b: liftRows(LIFT_B, week, true),
  };
  for (const rows of Object.values(templates)) {
    for (const row of rows) {
      if (row.id === 'db-rdl' && !previous.get('db-rdl')?.length) {
        row.rir = 'About 4';
        row.rir_min = 4;
      }
      compareWork(row, previous.get(row.id) || [], freshness);
      for (const alt of row.alternatives as any[]) {
        const hist = previous.get(alt.id) || [];
        if (hist.length > 0) {
          const last = hist[0]!;
          alt.last_work = { day: last.day, ...last.sets[last.sets.length - 1] };
        }
      }
    }
  }
  let adjustment: string | null = null;
  const wd = weekdayIndex(dayIso);
  if (freshness !== null && freshness < 3) {
    adjustment = nextLift
      ? 'Leg freshness was below 3/5. Halve lower-body work on the next lift and omit the optional run.'
      : 'Leg freshness was below 3/5. Omit the optional run.';
  } else if (freshness === 3) {
    adjustment = 'Leg freshness was 3/5. Hold volume and load, and omit optional running and practice.';
  } else if (wd === 1 || wd === 5) {
    const rows = wd === 1 ? templates.lift_a : templates.lift_b;
    adjustment = rows.find((r: any) => r.adjustment)?.adjustment ?? null;
  }

  const schedTitles = [
    'Boxing · Full fitness',
    'Lift A',
    'Boxing · Technique',
    'Recovery',
    'Boxing · Sparring',
    'Lift B',
    week >= 2 ? 'Optional easy run, walk or rest' : 'Easy walk or rest',
  ];
  const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];

  return {
    start: startIso,
    elapsed_week: elapsed,
    current_week: week,
    notes: FOUR_WEEK_NOTES,
    total_weeks: 4,
    state: !elapsed ? 'upcoming' : elapsed > 4 ? 'review' : 'active',
    schedule: dayNames.map((weekday, i) => ({ weekday, title: schedTitles[i]! })),
    templates,
    next_adjustment: adjustment,
    leg_freshness: freshness,
    next_lift_recovery: nextLift,
    creatine_restart: creatineRestart,
  };
}

function eightWeekRows(name: 'a' | 'b', week: number, reduced = false) {
  return EIGHT_WEEK_LIFTS[name].map((key) => {
    const move = EIGHT_WEEK_MOVES[key] || MOVES[key]!;
    const repRange = `${move.low}–${move.high}${move.perSide ? '/side' : ''}`;
    let sets = key === 'pull-up' || (week >= 3 && (key === 'db-split-squat' || key === 'goblet-squat')) ? 3 : 2;
    let rir = key === 'pull-up' || (week >= 3 && key !== 'ab-wheel') ? '2–3' : '3';
    if (week === 5) {
      sets -= 1;
      rir = '4';
    }
    const plannedSets = sets;
    if (reduced && week !== 5) {
      sets -= 1;
      rir = '4';
    }
    const row: Record<string, any> = {
      ...moveInfo(key),
      reps: repRange,
      rep_min: move.low,
      rep_max: move.high,
      sets,
      sets_max: sets,
      rest: move.rest,
      rir,
      rir_min: Number(rir[0]),
      hold_load: reduced || week === 5 || (week === 3 && (key === 'db-split-squat' || key === 'goblet-squat')),
      alternatives: (move.alternatives || []).map(moveInfo),
    };
    if (reduced && plannedSets !== sets) {
      row['planned_sets'] = plannedSets;
    }
    return row;
  });
}

export function buildEightWeekPlan(
  dayIso: string,
  selectedWeek: number,
  previous: Map<string, PastExerciseSession[]>,
  freshness: number | null,
  nextLift: boolean,
  creatineRestart: string | null,
) {
  const elapsed = Math.max(0, Math.floor(diffDaysIso(EIGHT_WEEK_START, dayIso) / 7) + 1);
  const week = Math.max(1, Math.min(EIGHT_WEEK_LENGTH, elapsed, Number.isFinite(selectedWeek) ? selectedWeek : 1));
  const reduced = Boolean(nextLift && freshness !== null && freshness < 3);
  const templates = {
    lift_a: eightWeekRows('a', week, reduced),
    lift_b: eightWeekRows('b', week, reduced),
    fallback_a: eightWeekRows('a', week, true),
    fallback_b: eightWeekRows('b', week, true),
  };
  for (const rows of Object.values(templates)) {
    for (const row of rows) {
      compareWork(row, previous.get(row.id) || [], freshness);
    }
  }
  const stages = CIRCUITS.map(([rounds, pushups, squats, rollouts], index) => {
    const start = addDaysIso(EIGHT_WEEK_START, index * 7);
    return {
      week: index + 1,
      start,
      end: addDaysIso(start, 6),
      rounds,
      pushups,
      squats,
      rollouts,
      run_km: RUN_KM[index]!,
      progress: EIGHT_WEEK_PROGRESS[index]!,
    };
  });
  const sched = [
    'Boxing workout · 18:00',
    'Workout A',
    'Boxing technique · 18:00',
    'Easy run',
    'Boxing sparring · 18:00',
    'Workout B and circuit',
    'Recovery',
  ];
  const dayNames = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
  let adjustment: string | null = null;
  if (reduced) {
    adjustment = 'Leg freshness was below 3/5. The next lift uses fewer sets and about 4 RIR. Leave out the circuit.';
  } else if (freshness === 3) {
    adjustment = 'Hold your last comfortable loads and repeat the last manageable run and circuit.';
  }
  return {
    start: EIGHT_WEEK_START,
    elapsed_week: elapsed,
    current_week: week,
    total_weeks: EIGHT_WEEK_LENGTH,
    state: !elapsed ? 'upcoming' : elapsed > EIGHT_WEEK_LENGTH ? 'review' : 'active',
    schedule: dayNames.map((weekday, i) => ({ weekday, title: sched[i]! })),
    notes: EIGHT_WEEK_NOTES,
    fuel: EIGHT_WEEK_FUEL,
    stages,
    templates,
    next_adjustment: adjustment,
    leg_freshness: freshness,
    next_lift_recovery: nextLift,
    creatine_restart: creatineRestart,
  };
}

function planReminders(afterglow: boolean): TrainingBlock[] {
  const basics: TrainingBlock[] = [
    {
      slot: 'first-spring',
      title: 'First Spring · Plain water',
      kind: 'reminder',
      steps: ['Drink normal plain water before optional morning movement.'],
      muscle_groups: [],
    },
    {
      slot: 'creatine',
      title: 'Power · Breakfast creatine',
      kind: 'reminder',
      steps: ['Planned 3 g at breakfast. Record the amount actually taken.'],
      muscle_groups: [],
    },
  ];
  if (afterglow) {
    basics.push({
      slot: 'afterglow',
      title: 'Afterglow · Post-training water',
      kind: 'reminder',
      steps: ['After a hard lift or boxing, drink plain water and have a normal meal.'],
      muscle_groups: [],
      optional: true,
    });
  }
  return basics;
}

export function planDayBlocks(plan: any, dayIso: string): TrainingBlock[] {
  const weekday = weekdayIndex(dayIso);
  const sessions: TrainingBlock[] = [];
  if (plan.total_weeks === EIGHT_WEEK_LENGTH) {
    if (BOXING_DAYS[weekday]) {
      sessions.push({
        slot: 'boxing',
        title: BOXING_DAYS[weekday]!,
        kind: 'session',
        muscle_groups: BOXING_MUSCLES,
        steps: ['Coach-led session at 18:00 Johannesburg time.', 'Log minutes, effort and one note about stamina or footwork.'],
      });
    }
    if (plan.state !== 'active') {
      return [...sessions, ...planReminders(Boolean(BOXING_DAYS[weekday]))];
    }
    const stage = plan.stages[plan.current_week - 1];
    if (weekday === 1 || weekday === 5) {
      const name = weekday === 1 ? 'a' : 'b';
      const rows = plan.templates[`lift_${name}`];
      const muscles = Array.from(new Set(rows.flatMap((r: any) => r.muscle_groups))) as string[];
      sessions.push({
        slot: `athlete-lift-${name}`,
        title: `Workout ${name.toUpperCase()}`,
        kind: 'session',
        muscle_groups: muscles,
        steps: ['Warm up for 5–8 minutes and rehearse the first leg lift and press with a light load.', stage.progress],
        prescription: rows,
        fallback: plan.templates[`fallback_${name}`],
      });
      const freshness = plan.leg_freshness;
      if (weekday === 5 && (freshness === null || freshness >= 3)) {
        sessions.push({
          slot: 'athlete-circuit',
          title: 'Saturday circuit',
          kind: 'movement',
          optional: true,
          muscle_groups: ['chest', 'triceps', 'shoulders', 'quads', 'glutes', 'core'],
          steps: [
            `After Workout B, do ${stage.rounds} rounds of ${stage.pushups} push-ups, ${stage.squats} squats and ${stage.rollouts} kneeling rollouts.`,
            'Rest 30–60 seconds between moves and 60–90 seconds between rounds. Keep at least 4 reps in reserve.',
            'Advance when the last stage was controlled and the following boxing session felt normal.',
          ],
        });
      }
    } else {
      const short = weekday === 0 || weekday === 4;
      sessions.push({
        slot: 'athlete-morning',
        title: short ? 'Three-minute morning routine' : 'Easy morning routine',
        kind: 'movement',
        optional: true,
        muscle_groups: ['chest', 'quads', 'shoulders'],
        steps: short ? SHORT_MORNING : EASY_MORNING,
      });
    }
    if (weekday === 3) {
      sessions.push({
        slot: 'athlete-run',
        title: 'Thursday easy run',
        kind: 'movement',
        muscle_groups: ['quads', 'hamstrings', 'glutes', 'calves'],
        steps: [
          `Up to ${stage.run_km} km at full-sentence conversational effort.`,
          'Walk if tired or keep the last manageable distance if Friday boxing suffered. Compare the same 2.5 km route in Week 8.',
        ],
      });
    }
    if (weekday === 6) {
      sessions.push({
        slot: 'athlete-recovery',
        title: 'Rest or easy walk',
        kind: 'recovery',
        optional: true,
        muscle_groups: [],
        steps: ['Rest or walk at an easy pace for 20–30 minutes.'],
      });
    }
    return [...sessions, ...planReminders(Boolean(BOXING_DAYS[weekday]) || weekday === 1 || weekday === 5)];
  }

  // 4-week plan
  if (BOXING_DAYS[weekday]) {
    sessions.push({
      slot: 'boxing',
      title: BOXING_DAYS[weekday]!,
      kind: 'session',
      muscle_groups: BOXING_MUSCLES,
      steps: ['Record duration, session effort, leg freshness and one quality note.', 'Keep extra strength work off Monday and Friday.'],
    });
  }
  if (!plan.elapsed_week) {
    if (sessions.length === 0) {
      sessions.push({
        slot: 'athlete-recovery',
        title: 'Recovery · Walk or rest',
        kind: 'recovery',
        optional: true,
        muscle_groups: [],
        steps: ['Walk comfortably, choose gentle movement, or rest before the block begins.'],
      });
    }
    return [...sessions, ...planReminders(Boolean(BOXING_DAYS[weekday]))];
  }

  const freshness: number | null = plan.leg_freshness;
  const omitExtras = freshness !== null && freshness <= 3;
  if (weekday === 1 || weekday === 5) {
    const name = weekday === 1 ? 'a' : 'b';
    let rows = plan.templates[`lift_${name}`];
    let fallback = plan.templates[`fallback_${name}`];
    if (plan.next_lift_recovery && freshness !== null && freshness < 3) {
      rows = reduceLowerBody(rows);
      fallback = reduceLowerBody(fallback);
    }
    sessions.push({
      slot: `athlete-lift-${name}`,
      title: `Lift ${name.toUpperCase()}`,
      kind: 'session',
      muscle_groups: Array.from(new Set(rows.flatMap((r: any) => r.muscle_groups))) as string[],
      steps: [
        'Warm up before the working sets. Use the 25–35 minute fallback when needed.',
        'Keep working sets, practice, and warm-ups separate in the log.',
        'Leave a missed lift behind; Thursday stays a recovery day.',
      ],
      prescription: rows,
      fallback,
    });
  }
  if ((weekday === 2 || weekday === 6) && !omitExtras) {
    const practice = ['Two easy pull-up singles with 60–90 sec rest.'];
    const muscles = ['back', 'biceps', 'forearms'];
    if (weekday === 2) {
      practice.push('One set of 5 squats and one set of 8 bilateral calf raises. Keep at least 5 leg reps in reserve.');
      muscles.push('quads', 'glutes', 'calves');
    }
    sessions.push({
      slot: 'athlete-practice',
      title: 'Optional movement practice',
      kind: 'movement',
      optional: true,
      muscle_groups: muscles,
      steps: [...practice, 'Skip practice when tired.'],
    });
  }
  if (weekday === 2 || weekday === 3 || weekday === 6) {
    const mobility = 'Five minutes of mobility: ankle rocks 6/side, hip 90/90 switches 5/side, hip flexor stretch 20 sec/side, upper-back rotation 5/side.';
    const walk = 'Walk for 15–25 minutes at an easy pace, or rest.';
    sessions.push({
      slot: 'athlete-recovery',
      title: weekday === 2 ? 'Optional mobility' : 'Recovery · Walk or mobility',
      kind: 'recovery',
      optional: true,
      muscle_groups: [],
      steps: weekday === 6 ? [walk, mobility] : weekday === 2 ? [mobility] : ['Walk easily, choose comfortable mobility, or rest.'],
    });
  }
  if (weekday === 6 && plan.current_week >= 2 && !omitExtras) {
    sessions.push({
      slot: 'athlete-run',
      title: 'Optional easy run',
      kind: 'movement',
      optional: true,
      muscle_groups: ['quads', 'hamstrings', 'glutes', 'calves'],
      steps: [
        'If recovered, run 10–15 minutes on flat ground at 2–3/10 effort. You should be able to speak in full sentences.',
        'Omit if Monday boxing suffers or leg freshness is 3/5 or lower.',
      ],
    });
  }
  return [...sessions, ...planReminders(Boolean(BOXING_DAYS[weekday]) || weekday === 1 || weekday === 5)];
}

// --- Health Briefing ---

export const BRIEF_VOICES: Record<string, string> = {
  archivist: 'The Archivist',
  iron: 'The Iron Coach',
  morgan: 'Morgan Freeman',
  bane: 'Bane (Tom Hardy)',
};

function morningWeekMean(readings: Array<{ day: string; kg: number; condition?: string }>, endIso: string): [number | null, number] {
  const startIso = addDaysIso(endIso, -6);
  const cents = readings
    .filter((item) => item.condition === 'morning' && item.day >= startIso && item.day <= endIso)
    .map((item) => Math.round(item.kg * 100));
  if (cents.length === 0) return [null, 0];
  const sum = cents.reduce((a, b) => a + b, 0);
  return [Math.floor(sum / cents.length + 0.5) / 100, cents.length];
}

export function buildBriefSnapshot(training: any, water: any, habits: any[]) {
  const today = training.day as string;
  const entries = (training.history as any[]).filter((item) => item.day === today);
  const completed = entries.filter((item) => item.status === 'completed');
  const weighIns = training.bodyweight as Array<{ day: string; kg: number; condition?: string }>;
  const latest = weighIns[weighIns.length - 1] ?? null;
  const [mean, count] = morningWeekMean(weighIns, today);
  const [priorMean, priorCount] = morningWeekMean(weighIns, addDaysIso(today, -7));
  const agenda = (training.today as any[]).filter((item) => item.kind !== 'reminder');
  const basics = training.daily_basics[today] || { recovery: {}, reminders: {} };

  let comparison: any = null;
  for (const item of completed) {
    if (item.tracking?.sets) continue;
    const metric = item.reps ? 'reps' : 'minutes';
    if (!item[metric]) continue;
    const prior = (training.history as any[]).find(
      (entry) =>
        entry.day < today &&
        entry.status === 'completed' &&
        entry[metric] &&
        entry.title === item.title &&
        entry.exercise_id === item.exercise_id,
    );
    if (prior) {
      comparison = {
        title: item.title,
        unit: metric,
        today: item[metric],
        previous: prior[metric],
        previous_day: prior.day,
      };
      break;
    }
  }

  return {
    day: today,
    completed,
    skipped: entries.filter((item) => item.status === 'skipped'),
    planned: (training.today as any[]).filter((item) => item.kind === 'session' && item.status === 'pending').map((i) => i.title),
    athlete_plan: training.athlete_plan,
    prescribed: agenda.filter((item) => item.status === 'pending'),
    agenda,
    recovery: basics.recovery || {},
    prescriptions: agenda
      .filter((block) => block.prescription)
      .map((block) => ({ title: block.title, status: block.status, rows: block.prescription, fallback: block.fallback || [] })),
    water_ml: water.total_ml,
    reminders: basics.reminders || {},
    creatine_grams: basics.creatine_grams ?? null,
    bodyweight: latest,
    weight_average_kg: mean,
    weight_average_readings: count,
    weight_prior_average_kg: priorMean,
    weight_prior_average_readings: priorCount,
    weight_weekly_change_kg: mean !== null && priorMean !== null && Math.min(count, priorCount) >= 3 ? Math.round((mean - priorMean) * 100) / 100 : null,
    comparison,
    quit_goals: Object.entries(HEALTH_GOALS).map(([goal, label]) => {
      const match = habits.find((item) => item.health_goal === goal);
      return match
        ? { goal, label, clean_days: match.streak, lapsed_today: match.lapsed_today }
        : { goal, label, clean_days: null, lapsed_today: false };
    }),
  };
}

export function buildBriefText(data: any, voice: string): string {
  const plan = data.athlete_plan || {};
  const agenda = data.agenda as any[];
  const primary = agenda.find((b) => b.kind === 'session' && !b.optional);
  const session = primary || agenda.find((b) => b.kind === 'session');
  const title = session ? String(session.title).replace(/ · /g, ', ') : '';
  const pending = Boolean(session && session.status === 'pending');
  const direct = voice === 'iron' || voice === 'bane';
  let active = pending ? `${title} is on today’s plan.` : '';
  if (session && !pending) {
    active = `You ${session.status === 'completed' ? 'completed' : 'skipped'} ${title}.`;
  }

  const symptoms =
    Boolean(data.recovery?.symptom_note) ||
    (data.completed as any[]).some(
      (item) => item.tracking?.symptom_note || (item.tracking?.sets || []).some((s: any) => s.symptom_note),
    );
  if (symptoms) {
    return `You logged symptoms today. Review the note before your next effort. ${active}`.trim();
  }

  const freshness = plan.leg_freshness as number | null | undefined;
  if (pending && session?.slot === 'boxing' && session?.tracking?.leg_freshness) {
    const score = session.tracking.leg_freshness;
    const cue = score <= 2 ? 'Let your coach know your footwork feels limited.' : 'After sparring, add your session effort and a footwork note.';
    return `You rated your legs ${score} out of 5 after warm-up. ${cue}`;
  }
  if (pending && session?.slot === 'boxing') {
    return `${active} Rate your legs from one to five after warm-up, before the demanding rounds. After boxing, record your effort and one note about your footwork.`;
  }
  if (freshness !== null && freshness !== undefined && freshness <= 3) {
    let decision: string;
    if (freshness < 3) {
      decision =
        pending && session?.prescription && plan.next_lift_recovery
          ? 'Use the reduced lower-body sets shown in the prescription.'
          : plan.next_lift_recovery
            ? 'Keep the next lower-body session light.'
            : 'Keep today easy.';
      decision += ' Skip optional running.';
    } else {
      decision = 'Hold volume and load. Leave out optional running and practice.';
    }
    return `Your last boxing leg freshness was ${freshness} out of 5. ${decision} ${active}`.trim();
  }

  if (pending && session?.prescription) {
    const flagged = (session.prescription as any[]).find((row) => String(row.adjustment || '').toLowerCase().includes('symptom'));
    if (flagged) {
      return `${flagged.title} has a symptom note from the last session. Review it before repeating that movement. ${active}`;
    }
    return `${active} Log your prescription sets and reps with good form.`;
  }
  if (pending) {
    return `${active} When you finish, record what you did and how it felt.`;
  }
  if (session) {
    if (session.status === 'skipped') {
      return `${active} Leave the session on its scheduled day and continue with the next planned session.`;
    }
    return active + (direct ? ' Log how it felt, then recover.' : ' Record how it felt while the session is fresh, then give yourself time to recover.');
  }
  if (agenda.some((item) => item.kind === 'recovery')) {
    return 'Today is a recovery day. Walk easily, choose comfortable mobility, or rest. Leave any missed lift on its original day.';
  }
  if ((data.completed as any[]).length > 0) {
    const last = data.completed[0].title;
    if (data.comparison) {
      return `You logged ${data.comparison.title}. This time you recorded ${data.comparison.today} ${data.comparison.unit}, compared with ${data.comparison.previous} last time. Check how the effort felt before changing the next session.`;
    }
    return `You logged ${last}. Keep the record of your actual work and use it as a reference for your next session.`;
  }
  return 'There’s no scheduled training session today. If you train, log the exercise and actual effort so you have a baseline for next time.';
}
