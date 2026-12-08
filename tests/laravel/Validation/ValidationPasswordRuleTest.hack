namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type Illuminate\Contracts\Validation\{Rule as RuleContract, RuleMessage};
use type Illuminate\Http\Client\{Factory as HttpFactory, Request};
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{
    ClosureValidationRule,
    NotPwnedVerifier,
    RuleSet,
    Validator,
};
use type Illuminate\Validation\Rules\Password;

/**
 * Port of laravel/framework tests/Validation/ValidationPasswordRuleTest.php.
 *
 * The "Have I Been Pwned" API is faked through an HTTP client factory
 * given to a NotPwnedVerifier, which Password::setUncompromisedVerifier()
 * installs in place of Laravel's container binding and Http::fake(). The
 * closure custom rule is wrapped in ClosureValidationRule, and the
 * anonymous rule object is a named class. Laravel's instance call
 * `Password::sometimes()->min(8)` (static min() returning a new rule) is
 * written Password::min(8).
 *
 * Left out: testItCannotSetDefaultUsingGivenString (Hack's types reject a
 * string default where Laravel throws), and the Validator facade half of
 * testRequiredWithMissingValue (no facades).
 */
final class ValidationPasswordRuleTest extends TestCase {
    public function testString(): void {
        $this->fails(
            Password::min(3),
            vec[dict['foo' => 'bar'], vec['foo']],
            vec[
                'validation.string',
                'validation.min.string',
            ],
        );

        $this->fails(
            Password::min(3),
            vec[1234567, 545],
            vec[
                'validation.string',
            ],
        );

        $this->passes(Password::min(3), vec['abcd', '454qb^', '接2133手田']);
    }

    public function testMin(): void {
        $this->fails(
            new Password(8),
            vec['a', 'ff', '12'],
            vec[
                'validation.min.string',
            ],
        );

        $this->fails(
            Password::min(3),
            vec['a', 'ff', '12'],
            vec[
                'validation.min.string',
            ],
        );

        $this->passes(Password::min(3), vec['333', 'abcd']);
        $this->passes(new Password(8), vec['88888888']);
    }

    public function testMax(): void {
        $this->fails(
            Password::min(2)->max(4),
            vec['aaaaa', '11111111'],
            vec[
                'validation.max.string',
            ],
        );

        $this->passes(Password::min(2)->max(3), vec['aa', '111']);
    }

    public function testConditional(): void {
        $is_privileged_user = true;
        $rule = (new Password(8))->when(
            $is_privileged_user,
            ($rule, $_) ==> $rule->symbols(),
        );
        self::assertInstanceOf(Password::class, $rule);

        $this->fails(
            $rule,
            vec['aaaaaaaa', '11111111'],
            vec[
                'validation.password.symbols',
            ],
        );

        $is_privileged_user = false;
        $rule = (new Password(8))->when(
            $is_privileged_user,
            ($rule, $_) ==> $rule->symbols(),
        );
        self::assertInstanceOf(Password::class, $rule);

        $this->passes($rule, vec['aaaaaaaa', '11111111']);
    }

    public function testMixedCase(): void {
        $this->fails(
            Password::min(2)->mixedCase(),
            vec['nn', 'MM'],
            vec[
                'validation.password.mixed',
            ],
        );

        $this->passes(Password::min(2)->mixedCase(), vec['Nn', 'Mn', 'âA']);
    }

    public function testLetters(): void {
        $this->fails(
            Password::min(2)->letters(),
            vec['11', '22', '^^', '``', '**'],
            vec['validation.password.letters'],
        );

        $this->passes(
            Password::min(2)->letters(),
            vec['1a', 'b2', 'â1', '1 京都府'],
        );
    }

    public function testNumbers(): void {
        $this->fails(
            Password::min(2)->numbers(),
            vec['aa', 'bb', '  a', '京都府'],
            vec['validation.password.numbers'],
        );

        $this->passes(
            Password::min(2)->numbers(),
            vec['1a', 'b2', '00', '京都府 1'],
        );
    }

    public function testDefaultRules(): void {
        $this->fails(
            Password::min(3),
            vec[null],
            vec[
                'validation.string',
                'validation.min.string',
            ],
        );
    }

    public function testSymbols(): void {
        $this->fails(
            Password::min(2)->symbols(),
            vec['ab', '1v'],
            vec[
                'validation.password.symbols',
            ],
        );

        $this->passes(
            Password::min(2)->symbols(),
            vec['n^d', 'd^!', 'âè$', '金廿土弓竹中；'],
        );
    }

    public function testUncompromised(): void {
        // These are treated as compromised, with a breach count high enough
        // to still be considered compromised past the raised threshold used
        // further below.
        $this->fakePwnedPasswordsApi(dict[
            '123456' => 25000000,
            'password' => 10000000,
            'welcome' => 500000,
            'abc123' => 300000,
            '123456789' => 20000000,
            '12345678' => 15000000,
            'nuno' => 5000000,
        ]);

        $this->fails(
            Password::min(2)->uncompromised(),
            vec[
                '123456',
                'password',
                'welcome',
                'abc123',
                '123456789',
                '12345678',
                'nuno',
            ],
            vec['validation.password.uncompromised'],
        );

        $this->passes(Password::min(2)->uncompromised(9999999), vec['nuno']);

        $this->passes(
            Password::min(2)->uncompromised(),
            vec[
                '手田日尸Ｚ難金木水口火女月土廿卜竹弓一十山',
                '!p8VrB',
                '&xe6VeKWF#n4',
                '%HurHUnw7zM!',
                'rundeliekend',
                '7Z^k5EvqQ9g%c!Jt9$ufnNpQy#Kf',
                'NRs*Gz2@hSmB$vVBSPDfqbRtEzk4nF7ZAbM29VMW$BPD%b2U%3VmJAcrY5eZGVxP%z%apnwSX',
            ],
        );
    }

    // Fake the "Have I Been Pwned" range API with deterministic responses,
    // so the uncompromised password rule never depends on a real, flaky
    // network call.
    protected function fakePwnedPasswordsApi(
        dict<string, int> $breachCountsByPassword,
    ): void {
        $factory = (new HttpFactory())->fake(async (Request $request) ==> {
            $parts = Str\split($request->url(), '/range/', 2);
            $prefix = $parts[1] ?? $parts[0];

            foreach ($breachCountsByPassword as $password => $count) {
                /* HAKANA_IGNORE[RedundantTypeComparison] sha1() is untyped in the hhi. */
                $hash = Str\uppercase(\sha1($password) as string);

                if (Str\starts_with($hash, $prefix)) {
                    return
                        HttpFactory::response(Str\slice($hash, 5).':'.$count);
                }
            }

            return HttpFactory::response('');
        });
        Password::setUncompromisedVerifier(new NotPwnedVerifier($factory));
    }

    public function testMessagesOrder(): void {
        $this->fakePwnedPasswordsApi(dict[
            'abcabcabc!' => 1000,
        ]);

        $makeRules = (): RuleSet ==>
            vec['required', Password::min(8)->mixedCase()->numbers()];

        $this->fails(
            $makeRules(),
            vec[null],
            vec[
                'validation.required',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['foo', 'azdazd'],
            vec[
                'validation.min.string',
                'validation.password.mixed',
                'validation.password.numbers',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['1231231'],
            vec[
                'validation.min.string',
                'validation.password.mixed',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['4564654564564'],
            vec[
                'validation.password.mixed',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['aaaaaaaaa', 'TJQSJQSIUQHS'],
            vec[
                'validation.password.mixed',
                'validation.password.numbers',
            ],
        );

        $this->passes($makeRules(), vec['4564654564564Abc']);

        $makeRules = (): RuleSet ==> vec[
            'nullable',
            'confirmed',
            Password::min(8)->letters()->symbols()->uncompromised(),
        ];

        $this->passes($makeRules(), vec[null]);

        $this->fails(
            $makeRules(),
            vec['foo', 'azdazd'],
            vec[
                'validation.min.string',
                'validation.password.symbols',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['1231231'],
            vec[
                'validation.min.string',
                'validation.password.letters',
                'validation.password.symbols',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['aaaaaaaaa', 'TJQSJQSIUQHS'],
            vec[
                'validation.password.symbols',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['4564654564564'],
            vec[
                'validation.password.letters',
                'validation.password.symbols',
            ],
        );

        $this->fails(
            $makeRules(),
            vec['abcabcabc!'],
            vec[
                'validation.password.uncompromised',
            ],
        );

        $v = new Validator(
            self::translator(),
            dict['my_password' => 'Nuno'],
            dict[
                'my_password' => vec[
                    'nullable',
                    'confirmed',
                    Password::min(3)->letters(),
                ],
            ],
        );

        self::assertFalse($v->passes());

        self::assertSame(
            dict['my_password' => vec['validation.confirmed']],
            $v->messages()->toArray(),
        );
    }

    public function testItCanUseDefault(): void {
        self::assertInstanceOf(Password::class, Password::default());
    }

    public function testItCanSetDefaultUsing(): void {
        self::assertInstanceOf(Password::class, Password::default());

        $password = Password::min(3);
        $password2 = Password::min(2)->mixedCase();

        Password::defaults(() ==> $password);

        $this->passes(
            Password::default(),
            vec['abcd', '454qb^', '接2133手田'],
        );
        self::assertSame($password, Password::default());
        self::assertInstanceOf(Password::class, Password::required());
        self::assertInstanceOf(Password::class, Password::sometimes());

        Password::defaults($password2);
        $this->passes(Password::default(), vec['Nn', 'Mn', 'âA']);
        self::assertSame($password2, Password::default());
        self::assertInstanceOf(Password::class, Password::required());
        self::assertInstanceOf(Password::class, Password::sometimes());
    }

    public function testItPassesWithValidDataIfTheSameValidationRulesAreReused(
    ): void {
        $rules = dict[
            'password' => Password::default(),
        ];

        $v = new Validator(
            self::translator(),
            dict['password' => '1234'],
            $rules,
        );

        self::assertFalse($v->passes());

        $v1 = new Validator(
            self::translator(),
            dict['password' => '12341234'],
            $rules,
        );

        self::assertTrue($v1->passes());
    }

    public function testCustomMessages(): void {
        $rules = dict[
            'my_password' => Password::min(6)->letters(),
        ];

        $messages = dict[
            'min' => 'Message for validating length',
            'password.letters' => 'Message for validating letters',
        ];

        $v = new Validator(
            self::translator(),
            dict['my_password' => '1234'],
            $rules,
            $messages,
        );

        self::assertFalse($v->passes());

        self::assertSame(
            dict['my_password' => vec(\array_values($messages))],
            $v->messages()->toArray(),
        );
    }

    public function testPassesWithCustomRules(): void {
        $closureRule = new ClosureValidationRule((
            $_attribute,
            $value,
            $fail,
        ) ==> {
            if ($value !== 'aa') {
                /* HAKANA_IGNORE[TooFewArguments] The message argument is optional. */
                $fail('Custom rule closure failed');
            }
        });

        $ruleObject = new ValidationPasswordRuleTestRuleObject();

        $this->passes(Password::min(2)->rules($closureRule), vec['aa']);
        $this->passes(Password::min(2)->rules(vec[$closureRule]), vec['aa']);
        $this->passes(Password::min(2)->rules($ruleObject), vec['aa']);
        $this->passes(
            Password::min(2)->rules(vec[$closureRule, $ruleObject]),
            vec['aa'],
        );

        $this->fails(
            Password::min(2)->rules($closureRule),
            vec['ab'],
            vec[
                'Custom rule closure failed',
            ],
        );

        $this->fails(
            Password::min(2)->rules($ruleObject),
            vec['ab'],
            vec[
                'Custom rule object failed',
            ],
        );
    }

    public function testCanRetrieveAllRulesApplied(): void {
        $password = Password::min(2)
            ->max(4)
            ->mixedCase()
            ->numbers()
            ->letters()
            ->symbols();

        self::assertSame(
            shape(
                'min' => 2,
                'max' => 4,
                'mixedCase' => true,
                'letters' => true,
                'numbers' => true,
                'symbols' => true,
                'uncompromised' => false,
                'compromisedThreshold' => 0,
                'customRules' => vec[],
            ),
            $password->appliedRules(),
        );

        $password = Password::min(2);

        self::assertSame(
            shape(
                'min' => 2,
                'max' => null,
                'mixedCase' => false,
                'letters' => false,
                'numbers' => false,
                'symbols' => false,
                'uncompromised' => false,
                'compromisedThreshold' => 0,
                'customRules' => vec[],
            ),
            $password->appliedRules(),
        );
    }

    public function testRequired(): void {
        $this->fails(
            Password::required(),
            vec[null],
            vec[
                'validation.required',
            ],
        );

        $this->passes(Password::required(), vec['12345678', 'password123']);

        $this->fails(
            vec[Password::required()],
            vec['short'],
            vec[
                'validation.min.string',
            ],
        );

        $this->passes(
            Password::required()->mixedCase()->numbers(),
            vec['Password1'],
        );

        // Ensure it still correct when using array
        $this->passes(
            vec[Password::required()],
            vec['12345678', 'password123'],
        );

        $this->fails(
            vec[Password::required()],
            vec['short'],
            vec[
                'validation.min.string',
            ],
        );

        $this->passes(
            vec['string', Password::required()],
            vec['12345678', 'password123'],
        );

        $this->passes(
            vec[Password::required()->mixedCase()->numbers()],
            vec['Password1'],
        );

        // Test with custom defaults
        Password::defaults(Password::min(6)->letters());

        $this->fails(
            Password::required(),
            vec[null],
            vec[
                'validation.required',
            ],
        );

        $this->passes(Password::required(), vec['Password123', 'password123']);
        $this->passes(
            vec[Password::required()],
            vec['Password123', 'password123'],
        );
    }

    public function testSometimes(): void {
        $this->fails(
            Password::sometimes(),
            vec['short'],
            vec[
                'validation.min.string',
            ],
        );

        $this->passes(Password::sometimes(), vec['12345678', 'password123']);

        $this->fails(
            vec[Password::sometimes()],
            vec['12345'],
            vec[
                'validation.min.string',
            ],
        );

        $this->passes(
            Password::sometimes()->mixedCase()->numbers(),
            vec['Password1'],
        );

        // Ensure it still correct when using array
        $this->passes(
            vec[Password::sometimes()],
            vec['12345678', 'password123'],
        );

        $this->fails(
            vec[Password::sometimes()],
            vec['12345'],
            vec[
                'validation.min.string',
            ],
        );

        $this->passes(
            vec['string', Password::sometimes()],
            vec['12345678', 'password123'],
        );

        $this->passes(
            vec[Password::sometimes()->mixedCase()->numbers()],
            vec['Password1'],
        );

        // Test with custom defaults
        Password::defaults(Password::min(6)->letters());

        $this->passes(Password::sometimes(), vec['Password123', 'password123']);
        $this->passes(
            vec[Password::sometimes()],
            vec['Password123', 'password123'],
        );
    }

    public function testRequiredWithMissingValue(): void {
        $v = new Validator(
            self::translator(),
            dict[],
            dict['password' => vec[Password::required()]],
        );

        self::assertFalse($v->passes());
        self::assertArrayHasKey('password', $v->messages()->toArray());
        self::assertStringContainsString(
            'required',
            $v->messages()->first('password'),
        );
    }

    public function testNullableWithEmptyString(): void {
        $v = new Validator(
            self::translator(),
            dict['password' => ''],
            dict[
                'password' => vec[
                    'nullable',
                    Password::min(8)->letters()->numbers(),
                ],
            ],
        );

        self::assertTrue($v->passes());

        $v = new Validator(
            self::translator(),
            dict['password' => null],
            dict[
                'password' => vec[
                    'nullable',
                    Password::min(8)->letters()->numbers(),
                ],
            ],
        );

        self::assertTrue($v->passes());

        $v = new Validator(
            self::translator(),
            dict['password' => ''],
            dict[
                'password' => vec[
                    'nullable',
                    Password::min(8)->letters()->numbers(),
                ],
            ],
        );

        self::assertTrue($v->passes());
    }

    public function testItCanReturnsAsUnpackedArray(): void {
        self::assertSame(
            vec['required', 'string', 'min:8'],
            vec(Password::required()),
        );
        self::assertSame(
            vec['sometimes', 'string', 'min:8'],
            vec(Password::sometimes()),
        );
    }

    public function testToPasswordRulesString(): void {
        self::assertSame(
            'minlength: 8;',
            Password::min(8)->toPasswordRulesString(),
        );

        self::assertSame(
            'minlength: 8; maxlength: 64;',
            Password::min(8)->max(64)->toPasswordRulesString(),
        );

        self::assertSame(
            'minlength: 8; required: lower; required: upper;',
            Password::min(8)->mixedCase()->toPasswordRulesString(),
        );

        self::assertSame(
            'minlength: 8; required: lower;',
            Password::min(8)->letters()->toPasswordRulesString(),
        );

        self::assertSame(
            'minlength: 8; required: digit;',
            Password::min(8)->numbers()->toPasswordRulesString(),
        );

        self::assertSame(
            'minlength: 8; required: special;',
            Password::min(8)->symbols()->toPasswordRulesString(),
        );

        self::assertSame(
            'minlength: 12; maxlength: 64; required: lower; required: upper; required: digit; required: special;',
            Password::min(12)
                ->max(64)
                ->mixedCase()
                ->numbers()
                ->symbols()
                ->toPasswordRulesString(),
        );
    }

    protected function passes(RuleSet $rule, vec<mixed> $values): void {
        $this->assertValidationRules($rule, $values, true, vec[]);
    }

    protected function fails(
        RuleSet $rule,
        vec<mixed> $values,
        vec<string> $messages,
    ): void {
        $this->assertValidationRules($rule, $values, false, $messages);
    }

    protected function assertValidationRules(
        RuleSet $rule,
        vec<mixed> $values,
        bool $result,
        vec<string> $messages,
    ): void {
        foreach ($values as $value) {
            $v = new Validator(
                self::translator(),
                dict[
                    'my_password' => $value,
                    'my_password_confirmation' => $value,
                ],
                dict['my_password' => $rule is Password ? clone $rule : $rule],
            );

            self::assertSame($result, $v->passes());

            self::assertSame(
                $result ? dict[] : dict['my_password' => $messages],
                $v->messages()->toArray(),
            );
        }
    }

    private static function translator(): Translator {
        return new Translator(new ArrayLoader(), 'en');
    }

    <<__Override>>
    protected function tearDown(): void {
        Password::$defaultCallback = null;
        Password::setUncompromisedVerifier(null);
    }
}

// The upstream test's anonymous rule object.
final class ValidationPasswordRuleTestRuleObject implements RuleContract {
    public function passes(string $_attribute, mixed $value): bool {
        return $value === 'aa';
    }

    public function message(): RuleMessage {
        return 'Custom rule object failed';
    }
}

<<__EntryPoint>>
async function laravel_validation_password_rule_test(): Awaitable<void> {
    await (new ValidationPasswordRuleTest())->run();
}
