namespace Hacklar\Test;

use namespace HH\Lib\C;
use type HH\Lib\Ref;
use type Illuminate\Http\{Request, UploadedFile};

enum InputPriority: int {
    NORMAL = 0;
    HIGH = 1;
}

function request_form_mutation(): void {
    $request = new Request(
        'POST',
        '/',
        'raw form body',
        dict[],
        dict[],
        dict[
            'page' => '2',
            'query' => dict['sort' => null],
            'profile' => dict['queryOnly' => true],
        ],
    );
    $request->form = dict[
        'profile' => dict['name' => 'Ada', 'nickname' => null],
        'optional' => null,
        'literal.dot' => null,
        'enabled' => false,
        'users' => vec[dict['id' => 1, 'name' => 'Original']],
        'count' => 0,
        'scalar' => 'previous',
    ];
    $merged = $request
        ->merge(dict[
            'profile.name' => 'Grace',
            'users.0.name' => 'Existing',
            'users.1.name' => 'Appended',
            'scalar.nested' => true,
            3 => 'numeric top-level',
        ])
        ->mergeIfMissing(dict[
            'profile.name' => 'do not replace',
            'profile.nickname' => 'do not replace null',
            'optional' => 'do not replace null',
            'literal.dot' => 'do not replace literal key',
            'enabled' => 'do not replace false',
            'count' => 'do not replace zero',
            'page' => 'do not write the query fallback',
            'query.sort' => 'do not replace null query fallback',
            'profile.queryOnly' =>
                'add because the form shadows the query profile',
            'status' => 'new',
        ]);
    invariant(
        $merged->form ===
            dict[
                'profile' => dict[
                    'name' => 'Grace',
                    'nickname' => null,
                    'queryOnly' =>
                        'add because the form shadows the query profile',
                ],
                'optional' => null,
                'literal.dot' => null,
                'enabled' => false,
                'users' => vec[
                    dict['id' => 1, 'name' => 'Existing'],
                    dict['name' => 'Appended'],
                ],
                'count' => 0,
                'scalar' => dict['nested' => true],
                3 => 'numeric top-level',
                'status' => 'new',
            ] &&
            /* HAKANA_IGNORE[StrictObjectEquality] Verify the fluent methods return the mutated request. */
            $request === $merged &&
            ($request->input()['page'] ?? null) === '2' &&
            $request->body === 'raw form body',
        'Form merging uses nested input paths and preserves existing values and query fallback',
    );
    $replaced = $request->replace(dict['only.literal' => 'remain literal']);
    invariant(
        $replaced->form === dict['only.literal' => 'remain literal'] &&
            $request->input() ===
                dict[
                    'only.literal' => 'remain literal',
                    'page' => '2',
                    'query' => dict['sort' => null],
                    'profile' => dict['queryOnly' => true],
                ],
        'Replacing form input preserves literal keys and leaves query fallback available',
    );
}

function request_query_mutation(): void {
    foreach (vec['GET', 'HEAD'] as $method) {
        $request = new Request(
            $method,
            '/',
            '',
            dict[],
            dict[],
            dict['filters' => dict['old' => true]],
        );
        $request->form = dict['untouched' => true];
        $before = $request
            ->merge(dict['filters.new' => true])
            ->mergeIfMissing(dict['filters.old' => false, 'page' => 3]);
        invariant(
            $before->query ===
                dict[
                    'filters' => dict['old' => true, 'new' => true],
                    'page' => 3,
                ] &&
                $request->input() === $before->query &&
                $request->form === dict['untouched' => true],
            'GET and HEAD mutate the query bag',
        );
        invariant(
            $request->replace(dict['q' => 'query term'])->query('q') ===
                'query term' &&
                $request->input() === dict['q' => 'query term'],
            'Replacing the query bag removes its old values',
        );
    }
}

function request_json_mutation(): void {
    $body = '{"items":[{"priority":null}],"first":true}';
    $request = new Request(
        'GET',
        '/',
        $body,
        dict['content-type' => 'application/vnd.example+json; charset=utf-8'],
        dict[],
        dict['first' => false, 'page' => null],
    );
    $request
        ->mergeIfMissing(dict['page' => 1, 'items.0.priority' => 'skip'])
        ->merge(
            dict['items.0.note' => 'normalized', 'items.3.note' => 'sparse'],
        );
    $input = $request->input();
    invariant(
        $request->json() ===
            dict[
                'items' => dict[
                    0 => dict['priority' => null, 'note' => 'normalized'],
                    3 => dict['note' => 'sparse'],
                ],
                'first' => true,
            ] &&
            C\contains_key($input, 'page') &&
            $input['page'] is null &&
            $request->query === dict['first' => false, 'page' => null],
        'JSON input takes precedence over GET query input and sparse paths preserve numeric keys',
    );
    invariant(
        $request->replace(dict[])->json() === dict[] &&
            $request->body === $body &&
            $request->input() === dict['first' => false, 'page' => null],
        'JSON replacement may be empty and keeps the public body and query intact',
    );
    $request->body = '{"changed":"outside normalization"}';
    invariant(
        $request->json() === dict['changed' => 'outside normalization'],
        'An explicit change to the raw body provides fresh JSON input',
    );
}

function request_input_collection(): void {
    $noFile = dict['empty' => dict['error' => \UPLOAD_ERR_NO_FILE]];
    $request = new Request(
        'POST',
        '/',
        '',
        dict[],
        dict[],
        dict['count' => 4, 'page' => 2],
        '',
        dict[
            'count' => 0,
            'rows' => vec[dict['name' => null]],
            'a.b' => 'literal',
        ],
        '',
        'http',
        $noFile,
    );
    invariant(
        $request->all() === $request->input() &&
            $request->all(vec[]) === $request->input() &&
            $request->keys() === vec['count', 'rows', 'a.b', 'page', 'empty'] &&
            !$request->hasFile('empty') &&
            $request->allFiles() === dict[] &&
            UploadedFile::collect($noFile, 'empty') === dict[],
        'Input collection retains values and skips an unselected file',
    );
    invariant(
        $request->all('rows.0.name', 'a.b', 'count', 'missing') ===
            dict[
                'rows' => dict[0 => dict['name' => null]],
                'a' => dict['b' => 'literal'],
                'count' => 0,
                'missing' => null,
            ] &&
            $request->all(vec['page']) === dict['page' => 2],
        'All selects exact or dotted paths and includes absent keys as null',
    );
}

function request_keyed_data(): void {
    $request = new Request(
        'POST',
        '/',
        '',
        dict[],
        dict[],
        dict['query' => dict['page' => '2'], 'count' => 12],
        '',
        dict[
            'rows' => vec[
                dict['id' => 1, 'name' => 'Ada'],
                dict['id' => 2, 'name' => null],
                dict['id' => 3],
            ],
            'exact.only' => 'literal',
            'literal.dot' => 'outer',
            'literal' => dict['dot' => 'inner'],
            'markers' => dict[
                '*' => 'star',
                '{first}' => 'literal first',
                '{last}' => 'literal last',
            ],
            'blank' => " \t\n",
            'false' => false,
            'count' => 0,
            'empty' => vec[],
            5 => 'numeric',
        ],
    );
    invariant(
        $request->has('rows.1.name', 'query.page', 5) &&
            $request->exists(vec['exact.only', 'literal.dot']) &&
            !$request->missing(vec['rows.1.name', 'query.page']) &&
            $request->missing(vec['rows.1.name', 'rows.3.name']) &&
            !$request->has('rows.*.name') &&
            $request->hasAny(vec['missing', 'rows.1.name']) &&
            !$request->hasAny(vec[]) &&
            $request->has(vec[]) &&
            $request->has('markers.*'),
        'Presence finds nulls and exact keys, preserving Laravel quantifiers',
    );
    invariant(
        $request->inputValue('literal.dot') === 'inner' &&
            $request->inputValue('exact.only', 'fallback') === 'fallback' &&
            $request->inputValue('rows.1.name', 'fallback') is null &&
            $request->inputValue('rows.2.name', () ==> 'computed') ===
                'computed' &&
            $request->inputValue('rows.*.name') === vec['Ada', null, null] &&
            $request->inputValue('rows.{first}.name') === 'Ada' &&
            $request->inputValue('rows.{last}.id') === 3 &&
            $request->inputValue('markers.\\*') === 'star' &&
            $request->inputValue('markers.\\{first}') === 'literal first' &&
            $request->inputValue('markers.\\{last}') === 'literal last' &&
            $request->inputValue(5) === 'numeric' &&
            $request->inputValue('query.page') === '2' &&
            $request->inputValue('count') === 0,
        'Keyed input follows data navigation and leaves present nulls intact',
    );
    invariant(
        $request->filled('false', 'count', 'empty') &&
            !$request->filled('rows.1.name') &&
            $request->isNotFilled('rows.1.name', 'blank', 'missing') &&
            !$request->isNotFilled('rows.1.name', 'count') &&
            $request->anyFilled(vec['blank', 'count']) &&
            !$request->anyFilled(vec[]),
        'Booleans, zero and empty arrays count as filled',
    );
    invariant(
        $request->array() === $request->input() &&
            $request->collect()->all() === $request->input() &&
            $request->array('rows.*.name') ===
                dict[0 => 'Ada', 1 => null, 2 => null] &&
            $request->collect('count')->all() === dict[0 => 0] &&
            $request->array('false') === dict[0 => false] &&
            $request->array('rows.1.name') === dict[] &&
            $request->collect(5)->all() === dict[0 => 'numeric'] &&
            $request->array(vec[]) === dict[] &&
            $request->collect(vec['rows.1.name', 'query.page', 'absent', 5])
                ->all() ===
                dict[
                    'rows' => dict[1 => dict['name' => null]],
                    'query' => dict['page' => '2'],
                    5 => 'numeric',
                ],
        'Array and collect project keyed input and use only for lists of keys',
    );
    $only = $request->only(
        'rows.1.name',
        'rows.*.name',
        'markers.\\*',
        'exact.only',
        'query.page',
    );
    invariant(
        $only ===
            dict[
                'rows' => dict[
                    1 => dict['name' => null],
                    '*' => dict['name' => vec['Ada', null, null]],
                ],
                'markers' => dict['\\*' => 'star'],
                'query' => dict['page' => '2'],
            ],
        'Only skips absent paths and keeps the requested selection structure',
    );
    $trimmed = $request->except('literal.dot', 'rows.1.name', 'markers.*');
    $withHole = $request->except('rows.0')['rows'] ?? null;
    $contiguous = $request->except('rows.2')['rows'] ?? null;
    invariant(
        !C\contains_key($trimmed, 'literal.dot') &&
            ($trimmed['literal'] ?? null) === dict['dot' => 'inner'] &&
            ($trimmed['rows'] ?? null) ===
                vec[
                    dict['id' => 1, 'name' => 'Ada'],
                    dict['id' => 2],
                    dict['id' => 3],
                ] &&
            ($trimmed['markers'] ?? null) ===
                dict[
                    '{first}' => 'literal first',
                    '{last}' => 'literal last',
                ] &&
            $withHole ===
                dict[
                    1 => dict['id' => 2, 'name' => null],
                    2 => dict['id' => 3],
                ] &&
            $contiguous ===
                vec[
                    dict['id' => 1, 'name' => 'Ada'],
                    dict['id' => 2, 'name' => null],
                ] &&
            $request->exists('literal.dot', 'rows.1.name'),
        'Except removes literal and nested keys without mutation or reindexing',
    );
}

function request_scalar_data(): void {
    $request = new Request(
        'POST',
        '/',
        '{"filters":{"enabled":" YES ","false":"off","blank":"  ","count":"+12","fraction":"12.75","valid":true,"nil":null,"invalid":"word"}}',
        dict['content-type' => 'application/json'],
        dict[],
        dict['page' => '30'],
    );
    invariant(
        $request->boolean('filters.enabled') === true &&
            $request->boolean('filters.false', true, true) === false &&
            $request->boolean('filters.blank', true, true) === true &&
            $request->boolean('filters.nil', true, true) === true &&
            $request->boolean('filters.invalid', true, true) === true &&
            $request->boolean('filters.invalid', true) === false &&
            $request->boolean('missing', true) === true &&
            $request->boolean() === false,
        'Boolean input distinguishes false, missing, blank, and invalid values',
    );
    invariant(
        $request->integer('filters.count', 0, true) === 12 &&
            $request->integer('filters.fraction') === 12 &&
            $request->integer('filters.fraction', 8, true) === 8 &&
            $request->integer('filters.valid', 9, true) === 9 &&
            $request->integer('filters.valid') === 1 &&
            $request->integer('filters.nil') === 0 &&
            $request->integer('page', 0, true) === 30 &&
            $request->float('filters.fraction', 0.0, true) === 12.75 &&
            $request->float('filters.valid', 3.0, true) === 3.0 &&
            $request->float('filters.invalid') === 0.0 &&
            $request->float('missing', 4.5) === 4.5,
        'Typed input uses PHP-compatible numeric coercion, strict validation, and query fallback',
    );
    invariant(
        $request->clamp('page', 0, 10) === 10 &&
            $request->clamp('filters.fraction', 0, 20) === 12.75 &&
            $request->clamp('filters.invalid', 0, 5, 3) === 3,
        'Clamping uses numeric data and applies the bounds to its fallback',
    );
}

function request_date_data(): void {
    $request = new Request(
        'POST',
        '/',
        '{"range":{"start":"29/02/2024 12:30","rollover":"2024-02-30","invalid":"broken date","blank":"  ","nil":null,"list":[]}}',
        dict['content-type' => 'application/json'],
        dict[],
        dict['end' => '2024-03-01T15:00:00+02:00'],
    );
    invariant(
        $request
            ->date(
                'range.start',
                '!d/m/Y H:i',
                new \DateTimeZone('America/New_York'),
            )
            ?->format('Y-m-d H:i:s P e') ===
            '2024-02-29 12:30:00 -05:00 America/New_York' &&
            $request->date('end', null, 'UTC')?->format('Y-m-d H:i:s P') ===
                '2024-03-01 15:00:00 +02:00' &&
            $request->date('end', 'c')?->format('Y-m-d H:i:s P') ===
                '2024-03-01 15:00:00 +02:00' &&
            $request->date('range.rollover', '!Y-m-d', 'UTC')
                ?->format('Y-m-d') ===
                '2024-03-01',
        'Date input uses the selected format and timezone, query fallback, and native rollover',
    );
    invariant(
        $request->date('range.blank') is null &&
            $request->date('range.nil', '!Y-m-d') is null &&
            $request->date('range.missing') is null,
        'Missing, null, and whitespace-only dates return null',
    );
    foreach (
        vec[
            tuple('range.invalid', null, null),
            tuple('range.start', '!Y-m-d', null),
            tuple('range.list', null, null),
            tuple('end', null, 'Invalid/Timezone'),
        ] as list($key, $format, $zone)
    ) {
        $rejected = false;
        try {
            invariant(
                $request->date($key, $format, $zone) is null,
                'Expected an invalid date',
            );
        } catch (\InvalidArgumentException $_) {
            $rejected = true;
        }
        invariant($rejected, 'Invalid date input throws');
    }
}

function request_enum_data(): void {
    $request = new Request(
        'POST',
        '/',
        '{"filters":{"normal":0,"priorities":[1,"unknown","0",true,1.1],"blank":"  ","nil":null}}',
        dict['content-type' => 'application/json'],
        dict[],
        dict['queryPriority' => '1'],
    );
    $calls = new Ref(0);
    $default = () ==> {
        $calls->value++;
        return InputPriority::HIGH;
    };
    invariant(
        $request->enum('filters.normal', InputPriority::class, $default) ===
            InputPriority::NORMAL &&
            $request->enum('queryPriority', InputPriority::class) ===
                InputPriority::HIGH &&
            $calls->value === 0 &&
            $request->enum('filters.blank', InputPriority::class, $default) ===
                InputPriority::HIGH &&
            $request->enum('filters.nil', InputPriority::class) is null &&
            $request->enum('missing', InputPriority::class) is null &&
            $calls->value === 1,
        'Enum input reads nested JSON and query fallbacks and resolves lazy defaults only when needed',
    );
    invariant(
        $request->enums('filters.priorities', InputPriority::class) ===
            dict[0 => InputPriority::HIGH, 2 => InputPriority::NORMAL] &&
            $request->enums('queryPriority', InputPriority::class) ===
                dict[0 => InputPriority::HIGH] &&
            $request->enums('filters.blank', InputPriority::class) === dict[],
        'Enum collections promote scalars, preserve sparse keys and zero cases, and skip unsupported values',
    );
    $seen = new Ref(vec[]);
    $request
        ->whenEnum(
            'queryPriority',
            InputPriority::class,
            $priority ==> {
                $seen->value[] = $priority;
            },
        );
    $request->whenEnum(
        'filters.blank',
        InputPriority::class,
        $priority ==> {
            $seen->value[] = $priority;
        },
        () ==> {
            $seen->value[] = null;
        },
    );
    invariant(
        $seen->value === vec[InputPriority::HIGH, null],
        'whenEnum runs the callback for a valid case and the default otherwise',
    );
}

<<__EntryPoint>>
function test_request_input(): void {
    request_form_mutation();
    request_query_mutation();
    request_json_mutation();
    request_input_collection();
    request_keyed_data();
    request_scalar_data();
    request_date_data();
    request_enum_data();
    echo "Request input mutation passed\n";
}
