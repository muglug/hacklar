namespace Hacklar\Test;

use type HH\Lib\Ref;
use type Illuminate\Queue\WorkerStopReason;
use type Illuminate\Validation\{ValidationException, Validator};

<<__EntryPoint>>
function validated_input_tests(): void {
    project_declared_input();
    project_sparse_input();
    project_date_input();
    project_enum_and_string_input();
    reject_invalid_projection();
    validation_failure_controls();
    validation_after_callbacks();
    retry_failed_validation_callback();
    conditional_and_identifier_input();
    validated_input_array_access();
    fluent_array_access();
    echo "Validated input projection passed\n";
}

function project_enum_and_string_input(): void {
    $validator = new Validator(null, dict[
        'job' => dict[
            'status' => 'timed_out',
            'private' => 'interrupted',
            'history' => dict['previous' => 'empty', 'current' => 'timed_out'],
        ],
    ]);
    $validator->field('job.status', vec[Validator::text(20)]);
    $validator->field('job.history.*', vec[Validator::text(20)]);
    $safe = $validator->safe();
    invariant(
        $safe->enum('job.status', WorkerStopReason::class) ===
            WorkerStopReason::TimedOut &&
            $safe->enum(
                'job.private',
                WorkerStopReason::class,
                WorkerStopReason::QueueEmpty,
            ) ===
                WorkerStopReason::QueueEmpty &&
            $safe->enums('job.history', WorkerStopReason::class) ===
                dict[
                    'previous' => WorkerStopReason::QueueEmpty,
                    'current' => WorkerStopReason::TimedOut,
                ] &&
            $safe->str('job.status')->toString() === 'timed_out' &&
            $safe->string('job.private', 'filtered')->toString() === 'filtered',
        'Enum and string accessors read only the validated projection',
    );
}

function project_date_input(): void {
    $validator = new Validator(null, dict[
        'report' =>
            dict['published' => '2024-12-20', 'internal' => '2024-01-01'],
    ]);
    $validator->field('report.published', vec[Validator::text(10)]);
    $safe = $validator->safe();
    invariant(
        $safe->date('report.published', '!Y-m-d', 'UTC')
            ?->format('Y-m-d H:i:s e') ===
            '2024-12-20 00:00:00 UTC' &&
            $safe->date('report.internal') is null,
        'Date input reads only from the validated projection',
    );
}

function project_declared_input(): void {
    $input = dict[
        'profile' => dict['name' => 'Ada', 'nickname' => null, 'admin' => true],
        'rows' => vec[
            dict['name' => 'one', 'hidden' => 'remove'],
            dict['name' => 'two', 'hidden' => 'remove'],
        ],
        'map' => dict[
            9 => dict['keep' => 'int', 'discard' => 'secret'],
            '09' => dict['keep' => 'string', 'discard' => 'secret'],
            'with.dot' => dict['keep' => 'dot', 'discard' => 'secret'],
        ],
        'unvalidated_parent' => dict['secret' => 'remove'],
        'empty' => vec[],
        'enabled' => 'selected',
        'disabled' => 'unselected',
        'undeclared' => 'remove',
    ];
    $runs = new Ref(0);
    $validator = new Validator(null, $input);
    $validator->field('profile', vec[Validator::required()]);
    $validator->field('profile.name', vec[
        $value ==> {
            $runs->value++;
            return $value === 'Ada' ? null : 'Unexpected name';
        },
    ]);
    $validator->field(
        'profile.nickname',
        vec[Validator::nullable(Validator::text(10))],
    );
    $validator->field('rows.1.name', vec[Validator::text(10)]);
    $validator->field('rows.0.name', vec[Validator::text(10)]);
    $validator->field('rows', vec[Validator::listOf(2, 3)]);
    $validator->field('map.*.keep', vec[Validator::text(10)]);
    $validator->field('map.9.keep', vec[Validator::required()]);
    $validator->field('unvalidated_parent', vec[Validator::required()]);
    $validator->field('unvalidated_parent.optional', vec[Validator::text(10)]);
    $validator->field('empty', vec[Validator::listOf(0, 1)]);
    $validator->field('empty.*.name', vec[Validator::text(10)]);
    $validator->field('not_present', vec[Validator::text(10)]);
    $validator->sometimes('enabled', vec[Validator::text(10)], $_ ==> true);
    $validator->sometimes('disabled', vec[Validator::text(10)], $_ ==> false);

    $expected = dict[
        'profile' => dict['name' => 'Ada', 'nickname' => null],
        'rows' => vec[dict['name' => 'one'], dict['name' => 'two']],
        'map' => dict[
            9 => dict['keep' => 'int'],
            '09' => dict['keep' => 'string'],
            'with.dot' => dict['keep' => 'dot'],
        ],
        'empty' => vec[],
        'enabled' => 'selected',
    ];
    $projected = $validator->validated();
    $safe = $validator->safe();
    invariant(
        $projected === $expected &&
            $safe->all() === $expected &&
            $safe->toArray() === $expected &&
            $runs->value === 1,
        'Validation projects only declared concrete fields without re-running rules',
    );
    invariant(
        $safe->keys() === vec['profile', 'rows', 'map', 'empty', 'enabled'] &&
            $safe->input('profile.nickname', 'fallback') is null &&
            $safe->has('profile.nickname') &&
            $safe->input('profile.admin', 'fallback') === 'fallback' &&
            $safe->only(vec['profile.nickname', 'profile.admin']) ===
                dict['profile' => dict['nickname' => null]] &&
            $safe->all(vec['enabled', 'disabled']) ===
                dict['enabled' => 'selected', 'disabled' => null] &&
            ($safe->except('profile.name')['profile'] ?? null) ===
                dict['nickname' => null],
        'Safe input helpers cannot expose an omitted sibling',
    );
    invariant(
        $safe->array() === $expected &&
            $safe->collect()->all() === $expected &&
            $safe->array('rows') ===
                dict[0 => dict['name' => 'one'], 1 => dict['name' => 'two']] &&
            $safe->collect('map')->all() === $expected['map'] &&
            $safe->array('profile.name') === dict[0 => 'Ada'] &&
            $safe->collect('profile.nickname')->all() === dict[] &&
            $safe->array('profile.admin') === dict[] &&
            $safe->array(
                vec['profile.nickname', 'profile.admin', 'enabled'],
            ) ===
                dict[
                    'profile' => dict['nickname' => null],
                    'enabled' => 'selected',
                ] &&
            $safe->collect(vec[])->all() === dict[],
        'Array and collect expose only the validated data and retain nested selection',
    );
    $merged = $safe->merge(dict['extra' => true, 'enabled' => 'overridden']);
    invariant(
        $merged->input('extra') === true &&
            $merged->input('enabled') === 'overridden' &&
            $safe->input('enabled') === 'selected' &&
            !$safe->has('extra'),
        'Merging creates another input snapshot',
    );
}

function project_sparse_input(): void {
    $validator = new Validator(null, dict[
        'rows' => vec[
            dict['name' => 'first'],
            dict['ignored' => true],
            dict['name' => 'third'],
        ],
        'whole' => vec['a', 'b'],
    ]);
    $validator->field('rows', vec[Validator::listOf(3, 3)]);
    $validator->field(
        'rows.*.name',
        vec[Validator::nullable(Validator::text(10))],
    );
    $validator->field('whole', vec[Validator::listOf(2, 2)]);
    invariant(
        $validator->safe()->all() ===
            dict[
                'rows' => dict[
                    0 => dict['name' => 'first'],
                    2 => dict['name' => 'third'],
                ],
                'whole' => vec['a', 'b'],
            ],
        'Sparse projections keep source indexes and explicitly selected lists',
    );
    $numbered = new Validator(null, dict[4 => 'validated', 7 => 'omit']);
    $numbered->field('4', vec[Validator::required()]);
    invariant(
        $numbered->safe()->merge(dict[4 => 'added'])->all() ===
            dict[0 => 'validated', 1 => 'added'],
        'Merging appends and renumbers integer keys',
    );
}

function reject_invalid_projection(): void {
    $validator = new Validator(null, dict[
        'rows' => dict[3 => dict['name' => ''], 7 => dict[]],
    ]);
    $validator->field('rows.*.name', vec[Validator::required()]);
    $validator->add('manual', 'Another validation failure');
    $errors = dict[
        'rows.3.name' => vec['This field is required.'],
        'rows.7.name' => vec['This field is required.'],
        'manual' => vec['Another validation failure'],
    ];
    try {
        $validator->validated();
        invariant_violation('Expected the validated projection to throw');
    } catch (ValidationException $failure) {
        invariant(
            $failure->errors() === $errors,
            'Validated reports every accumulated error on concrete paths',
        );
    }
    try {
        $validator->safe();
        invariant_violation('Expected safe input to throw');
    } catch (ValidationException $failure) {
        invariant(
            $failure->errors() === $errors,
            'Safe input propagates the same validation failures',
        );
    }
}

function validation_failure_controls(): void {
    $input = dict['emails' => vec['bad-address', 'also-invalid']];
    $bailing = new Validator(null, $input);
    $bailing->field('emails.*', vec[
        Validator::text(2),
        Validator::email(),
        Validator::bail(),
    ]);
    $bailing->field('later', vec[Validator::required()]);
    try {
        $bailing->check();
        invariant_violation('Expected failed rules');
    } catch (ValidationException $error) {
        invariant(
            $error->errors() ===
                dict[
                    'emails.0' => vec['Enter text of at most 2 characters.'],
                    'emails.1' => vec['Enter text of at most 2 characters.'],
                    'later' => vec['This field is required.'],
                ],
            'Bail applies even when listed last and stops each concrete field independently',
        );
    }

    $calls = new Ref(0);
    $stopping = (new Validator(null, $input))->stopOnFirstFailure();
    $stopping->field('emails.*', vec[
        Validator::text(2),
        Validator::email(),
    ]);
    $stopping->sometimes(
        'ignored',
        vec[$_value ==> {
            $calls->value += 10;
            return 'Unexpected conditional failure.';
        }],
        $_input ==> {
            $calls->value++;
            return true;
        },
    );
    $stopping->same('ignored', 'other');
    $stopping->field('later', vec[Validator::required()]);
    try {
        $stopping->safe();
        invariant_violation('Expected failed rules');
    } catch (ValidationException $error) {
        invariant(
            $error->errors() ===
                dict[
                    'emails.0' => vec[
                        'Enter text of at most 2 characters.',
                        'Enter a valid email address.',
                    ],
                ],
            'Stop-on-first-failure finishes the first failing field and skips later fields',
        );
    }

    $implicit = new Validator(null, dict['name' => null]);
    $implicit->field('name', vec[
        Validator::required(),
        $_value ==> {
            $calls->value++;
            return 'Unexpected second failure.';
        },
    ]);
    try {
        $implicit->validated();
        invariant_violation('Expected required validation error');
    } catch (ValidationException $error) {
        invariant(
            $error->errors() ===
                dict['name' => vec['This field is required.']] &&
                $calls->value === 1,
            'Conditional configuration still runs and a failed implicit rule ends its field',
        );
    }
}

function validation_after_callbacks(): void {
    $checks = new Ref(0);
    $callbacks = new Ref(0);
    $reject = new Ref(true);
    $input = dict['name' => 'Ada', 'role' => 'member'];
    $validator = new Validator(null, $input);
    $validator->field('name', vec[$_value ==> {
        $checks->value++;
        return null;
    }]);
    $validator = $validator->after(vec[
        (Validator $checked) ==> {
            $callbacks->value++;
            invariant(
                $checked->getData() === $input && $checked->passes(),
                'A callback can inspect data and the current pass without starting it again',
            );
            if ($reject->value) $checked->add('name', 'Name rejected.');
        },
        (Validator $checked) ==> {
            if ($checked->fails()) {
                invariant(
                    $checked->errors()->messages() ===
                        dict['name' => vec['Name rejected.']],
                    'Each callback sees earlier validation messages',
                );
                $checked->add('name', 'Name rejected.');
                $checked->add('name', 'Choose another name.');
            }
        },
    ]);
    invariant($validator->fails(), 'Callback failures affect the result');
    $errors = dict['name' => vec['Name rejected.', 'Choose another name.']];
    try {
        $validator->safe();
        invariant_violation('Expected a callback validation error');
    } catch (ValidationException $error) {
        invariant(
            $error->errors() === $errors &&
                $validator->errors()->messages() === $errors &&
                $callbacks->value === 1,
            'Validated output and error reads reuse a pass and keep unique callback errors',
        );
    }

    $reject->value = false;
    invariant(
        $validator->passes() &&
            $validator->validated() === dict['name' => 'Ada'] &&
            $checks->value === 1 &&
            $callbacks->value === 2,
        'A new explicit pass replaces callback errors while keeping eager rule results',
    );

    $validator->field('role', vec[Validator::required()]);
    invariant(
        $validator->safe()->all() === $input && $callbacks->value === 3,
        'Another eager field refreshes the callback result and selected input',
    );
    $validator = $validator->after(
        (Validator $checked) ==> $checked->add('role', 'Role rejected.'),
    );
    invariant(
        $validator->errors()->messages() ===
            dict['role' => vec['Role rejected.']] &&
            $callbacks->value === 4,
        'Registering a callback prompts the next read to run the updated list',
    );
}

function retry_failed_validation_callback(): void {
    $attempts = new Ref(0);
    $validator = (new Validator(null, dict[]))->stopOnFirstFailure()->after(
        (Validator $checked) ==> {
            $attempts->value++;
            invariant(
                $checked->errors()->messages() ===
                    dict['email' => vec['This field is required.']],
                'Callbacks run even after an eager failure stops validation',
            );
            if ($attempts->value === 1) {
                $checked->add('partial', 'Discard this message.');
                throw new \RuntimeException('After validation threw');
            }
            $checked->add('callback', 'Additional validation failure.');
        },
    );
    $validator->field('email', vec[Validator::required()]);
    try {
        $validator->check();
        invariant_violation('Expected a callback exception');
    } catch (\RuntimeException $error) {
        invariant(
            $error->getMessage() === 'After validation threw',
            'A callback exception propagates to its caller',
        );
    }

    invariant(
        $validator->fails() &&
            $validator->errors()->messages() ===
                dict[
                    'email' => vec['This field is required.'],
                    'callback' => vec['Additional validation failure.'],
                ] &&
            $attempts->value === 2,
        'Retry keeps eager errors and discards errors from the interrupted callback run',
    );
}

function conditional_and_identifier_input(): void {
    $data = new \Illuminate\Support\Fluent(dict[
        'name' => 'Ada',
        'blank' => '',
        'status' => 'timed_out',
        'id' => '6F9619FF-8B86-D011-B42D-00C04FC964FF',
        'ulid' => '01arz3ndektsv4rrffq69g5fav',
        'ttl' => 'PT90M',
        'wait' => '3',
        'phrase' => '2 days',
        'bad' => 'nope',
    ]);
    $seen = new Ref(vec[]);
    $data->whenHas('name', $v ==> {
        $seen->value[] = 'has:'.(string)$v;
    });
    $data->whenHas(
        'absent',
        $_ ==> {},
        () ==> {
            $seen->value[] = 'has-default';
        },
    );
    $data->whenFilled(
        'blank',
        $_ ==> {},
        () ==> {
            $seen->value[] = 'filled-default';
        },
    );
    $data->whenFilled('name', $v ==> {
        $seen->value[] = 'filled:'.(string)$v;
    });
    $data->whenMissing('absent', $_ ==> {
        $seen->value[] = 'missing';
    });
    $data->whenMissing(
        'name',
        $_ ==> {},
        () ==> {
            $seen->value[] = 'present';
        },
    );
    $data->whenEnum('status', WorkerStopReason::class, $reason ==> {
        $seen->value[] = 'enum:'.$reason;
    });
    $data->whenEnum(
        'bad',
        WorkerStopReason::class,
        $_ ==> {},
        () ==> {
            $seen->value[] = 'enum-default';
        },
    );
    $ttl = $data->interval('ttl');
    $wait = $data->interval('wait', 'minutes');
    $phrase = $data->interval('phrase');
    $badUuid = false;
    try {
        $data->uuid('bad');
    } catch (\InvalidArgumentException $_) {
        $badUuid = true;
    }
    $badUlid = false;
    try {
        $data->ulid('bad');
    } catch (\InvalidArgumentException $_) {
        $badUlid = true;
    }
    invariant(
        $seen->value ===
            vec[
                'has:Ada',
                'has-default',
                'filled-default',
                'filled:Ada',
                'missing',
                'present',
                'enum:timed_out',
                'enum-default',
            ] &&
            $data->uuid('id') === '6f9619ff-8b86-d011-b42d-00c04fc964ff' &&
            $data->uuid('blank') is null &&
            $data->ulid('ulid') === '01ARZ3NDEKTSV4RRFFQ69G5FAV' &&
            $data->ulid('blank') is null &&
            $ttl?->h === 0 &&
            $ttl?->i === 90 &&
            $wait?->i === 3 &&
            $phrase?->d === 2 &&
            $data->interval('blank') is null &&
            $badUuid &&
            $badUlid,
        'Conditional, identifier and interval input helpers',
    );
}

function validated_input_array_access(): void {
    $input = new \Illuminate\Support\ValidatedInput(
        dict['name' => 'Ada', 3 => 'three', 'empty' => null],
    );
    $input->offsetSet(null, 'appended');
    $input->offsetSet('role', 'admin');
    $input->offsetUnset('name');
    $input->offsetUnset('missing');
    $seen = dict[];
    foreach ($input->getIterator() as $key => $value)
        $seen[$key] = $value;
    invariant(
        !$input->offsetExists('name') &&
            !$input->offsetExists('empty') &&
            $input->offsetExists(4) &&
            $input->offsetGet(4) === 'appended' &&
            $input->offsetGet('missing') is null &&
            $seen ===
                dict[
                    3 => 'three',
                    'empty' => null,
                    4 => 'appended',
                    'role' => 'admin',
                ],
        'Validated input supports array-style access and iteration',
    );
}

function fluent_array_access(): void {
    $fluent =
        new \Illuminate\Support\Fluent(dict['name' => 'Ada', 'none' => null]);
    $fluent->offsetSet('role', 'admin');
    $fluent->offsetUnset('name');
    $seen = dict[];
    foreach ($fluent->getIterator() as $key => $value)
        $seen[$key] = $value;
    invariant(
        !$fluent->offsetExists('name') &&
            !$fluent->offsetExists('none') &&
            $fluent->offsetExists('role') &&
            $fluent->offsetGet('role') === 'admin' &&
            $fluent->offsetGet('missing') is null &&
            $seen === dict['none' => null, 'role' => 'admin'],
        'Fluent supports array-style access and iteration',
    );
}
