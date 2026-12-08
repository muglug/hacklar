namespace Hacklar\Test\Laravel\Validation;

use namespace HH\Lib\Str;
use type Hacklar\Test\Laravel\TestCase;
use type HackCompat\Testing\DataProvider;
use type Illuminate\Translation\{ArrayLoader, Translator};
use type Illuminate\Validation\{Rule, Validator};
use type Illuminate\Validation\Rules\Email;

/**
 * Port of laravel/framework tests/Validation/ValidationEmailRuleTest.php.
 *
 * The translator is built directly instead of resolved from a container.
 * #[TestWith] rows become data providers. Left out: testValidateMxRecord
 * and the validateMxRecord() assertions of testCombiningRules, which need
 * DNS lookups over the network; testMacro, as macros are not ported;
 * testNativeValidationVsRfcCompliant, which upstream checks no emails.
 */
final class ValidationEmailRuleTest extends TestCase {
    const string ATTRIBUTE = 'my_email';
    const string ATTRIBUTE_REPLACED = 'my email';
    const string MESSAGE = 'The my email must be a valid email address.';

    public function testBasic(): void {
        $this->fails(Email::default(), 'foo', vec[self::MESSAGE]);

        $this->fails(Rule::email(), 'foo', vec[self::MESSAGE]);

        $this->fails(Email::default(), 12345, vec[self::MESSAGE]);

        $this->fails(Rule::email(), 12345, vec[self::MESSAGE]);

        $this->passes(Email::default(), 'taylor@laravel.com');

        $this->passes(Rule::email(), 'taylor@laravel.com');

        $this->passes(Rule::email(), vec['taylor@laravel.com']);

        $this->passes(Email::default(), vec['taylor@laravel.com']);

        $this->passes(Email::default(), null);

        $this->passes(Rule::email(), null);
    }

    public function testEmailLengthLimit(): void {
        $localPart = Str\repeat('a', 64);
        $domainAtMaximumLength = Str\join(
            vec[
                Str\repeat('a', 62),
                Str\repeat('b', 62),
                Str\repeat('c', 60),
                Str\repeat('d', 2),
            ],
            '.',
        );
        $domainOverMaximumLength = Str\join(
            vec[
                Str\repeat('a', 62),
                Str\repeat('b', 62),
                Str\repeat('c', 62),
                'd',
            ],
            '.',
        );

        $this->passes('email', $localPart.'@'.$domainAtMaximumLength);

        $this->fails(
            'email',
            $localPart.'@'.$domainOverMaximumLength,
            vec[self::MESSAGE],
        );
    }

    private function fails(
        \Hacklar\Rule $rule,
        mixed $values,
        vec<string> $expectedMessages,
        ?string $customValidationMessage = null,
    ): void {
        $this->assertValidationRules(
            $rule,
            $values,
            false,
            $expectedMessages,
            $customValidationMessage,
        );
    }

    private function assertValidationRules(
        \Hacklar\Rule $rule,
        mixed $values,
        bool $expectToPass,
        vec<string> $expectedMessages = vec[],
        ?string $customValidationMessage = null,
    ): void {
        $values = $values is null
            ? vec[]
            : ($values is vec<_> ? $values : vec[$values]);

        $translator = new Translator(new ArrayLoader(), 'en');
        $translator->addLines(
            dict[
                'validation.email' =>
                    'The :attribute must be a valid email address.',
            ],
            'en',
        );

        foreach ($values as $value) {
            $v = new Validator(
                $translator,
                dict[self::ATTRIBUTE => $value],
                dict[self::ATTRIBUTE => $rule is Email ? clone $rule : $rule],
                $customValidationMessage is nonnull
                    ? dict[self::ATTRIBUTE.'.email' => $customValidationMessage]
                    : dict[],
            );

            // PHPUnit's message: 'Expected email input ... to pass/fail.'
            $input = \var_export($value, true);
            self::assertSame(
                $input.($expectToPass ? ' passes' : ' fails'),
                $input.($v->passes() ? ' passes' : ' fails'),
            );

            self::assertSame(
                vec[
                    $value,
                    $expectToPass
                        ? dict[]
                        : dict[self::ATTRIBUTE => $expectedMessages],
                ],
                vec[$value, $v->messages()->toArray()],
            );
        }
    }

    private function passes(\Hacklar\Rule $rule, mixed $values): void {
        $this->assertValidationRules($rule, $values, true);
    }

    public function testRfcCompliantStrict(): void {
        $emailThatFailsBothNonStrictButFailsInStrict =
            'username@sub..example.com';
        $emailThatPassesNonStrictButFailsInStrict = '"has space"@example.com';
        $emailThatPassesBothNonStrictAndInStrict = 'plainaddress@example.com';

        $this->fails(
            (new Email())->rfcCompliant(true),
            $emailThatPassesNonStrictButFailsInStrict,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->rfcCompliant(true),
            $emailThatPassesNonStrictButFailsInStrict,
            vec[self::MESSAGE],
        );

        $this->fails(
            (new Email())->rfcCompliant(true),
            $emailThatFailsBothNonStrictButFailsInStrict,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->rfcCompliant(true),
            $emailThatFailsBothNonStrictButFailsInStrict,
            vec[self::MESSAGE],
        );

        $this->passes(
            (new Email())->rfcCompliant(true),
            $emailThatPassesBothNonStrictAndInStrict,
        );

        $this->passes(
            Rule::email()->rfcCompliant(true),
            $emailThatPassesBothNonStrictAndInStrict,
        );
    }

    public function testStrict(): void {
        $emailThatFailsInStrict = 'username@sub..example.com';
        $emailThatPassesNonStrictButFailsInStrict = '"has space"@example.com';
        $emailThatPassesInStrict = 'plainaddress@example.com';

        $this->fails(
            (new Email())->strict(),
            $emailThatPassesNonStrictButFailsInStrict,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->strict(),
            $emailThatFailsInStrict,
            vec[self::MESSAGE],
        );

        $this->passes((new Email())->strict(), $emailThatPassesInStrict);

        $this->passes(Rule::email()->strict(), $emailThatPassesInStrict);
    }

    public function testPreventSpoofing(): void {
        // Contains a Cyrillic 'р' (U+0440), not a Latin 'p'.
        $this->fails(
            (new Email())->preventSpoofing(),
            'admin@examрle.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->preventSpoofing(),
            'admin@examрle.com',
            vec[self::MESSAGE],
        );

        $spoofingEmail = "admin@exam\u{0440}le.com";
        $this->fails(
            (new Email())->preventSpoofing(),
            $spoofingEmail,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->preventSpoofing(),
            $spoofingEmail,
            vec[self::MESSAGE],
        );

        $this->passes((new Email())->preventSpoofing(), 'admin@example.com');

        $this->passes(Rule::email()->preventSpoofing(), 'admin@example.com');

        $this->passes(
            (new Email())->preventSpoofing(),
            'test👨‍💻@domain.com',
        );

        $this->passes(
            Rule::email()->preventSpoofing(),
            'test👨‍💻@domain.com',
        );
    }

    public function testWithNativeValidation(): void {
        $this->fails(
            (new Email())->withNativeValidation(),
            'tést@domain.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->withNativeValidation(),
            'tést@domain.com',
            vec[self::MESSAGE],
        );

        $this->passes(
            (new Email())->withNativeValidation(),
            'admin@example.com',
        );

        $this->passes(
            Rule::email()->withNativeValidation(),
            'admin@example.com',
        );
    }

    public function testWithNativeValidationAllowUnicode(): void {
        $this->fails(
            (new Email())->withNativeValidation(true),
            'invalid.@example.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->withNativeValidation(true),
            'invalid.@example.com',
            vec[self::MESSAGE],
        );

        $this->passes(
            (new Email())->withNativeValidation(true),
            'tést@domain.com',
        );

        $this->passes(
            Rule::email()->withNativeValidation(true),
            'tést@domain.com',
        );

        $this->passes(
            (new Email())->withNativeValidation(true),
            'admin@example.com',
        );

        $this->passes(
            Rule::email()->withNativeValidation(true),
            'admin@example.com',
        );
    }

    public function testRfcCompliantNonStrict(): void {
        $this->fails(
            (new Email())->rfcCompliant(),
            'invalid.@example.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->rfcCompliant(),
            'invalid.@example.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            (new Email())->rfcCompliant(),
            'test👨‍💻@domain.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->rfcCompliant(),
            'test👨‍💻@domain.com',
            vec[self::MESSAGE],
        );

        $this->passes((new Email())->rfcCompliant(), 'admin@example.com');

        $this->passes(Rule::email()->rfcCompliant(), 'admin@example.com');

        $this->passes((new Email())->rfcCompliant(), 'tést@domain.com');

        $this->passes(Rule::email()->rfcCompliant(), 'tést@domain.com');
    }

    public function emailsThatPassOnRfcCompliantButFailOnStrict(
    ): vec<vec<string>> {
        return vec[
            vec['"has space"@example.com'], // Quoted local part with space
            vec['some(comment)@example.com'], // Comment in local part
            vec['abc."test"@example.com'], // Mixed quoted/unquoted local part
            vec[
                '"escaped\\\"quote"@example.com',
            ], // Escaped quote inside quoted local part
            vec['test@example'], // Domain without TLD
            vec['test@localhost'], // Domain without TLD
            vec[
                'name@[127.0.0.1]',
            ], // Local-part with domain-literal IPv4 address
            vec[
                'user@[IPv6:::1]',
            ], // Domain-literal with unusual IPv6 short form
            vec['a@[IPv6:2001:db8::1]'], // Domain-literal with normal IPv6
            vec['user@[IPv6:::]'], // invalid shorthand IPv6
            vec['"ab\\(c"@example.com'],
        ];
    }

    <<DataProvider('emailsThatPassOnRfcCompliantButFailOnStrict')>>
    public function testEmailsThatPassOnRfcCompliantButFailOnStrict(
        string $email,
    ): void {
        $this->passes(Rule::email()->rfcCompliant(), $email);

        $this->fails(
            Rule::email()->rfcCompliant(true),
            $email,
            vec[self::MESSAGE],
        );
    }

    public function emailsThatPassOnBothRfcCompliantAndStrict(
    ): vec<vec<string>> {
        return vec[
            vec['plainaddress@example.com'],
            vec['joe.smith@example.io'],
            vec['custom-tag+dev@example.org'],
            vec['hyphens--@example.org'],
            vec['underscore_name@example.co.uk'],
            vec['underscores__@example.org'],
            vec['user@subdomain.example.com'],
            vec['numbers123@domain.com'],
            vec['john-doe@some-domain.com'],
            vec['UPPERlower@example.org'],
            vec['dots.ok@sub.domain.io'],
            vec['some_email+tag@domain.dev'],
            vec['a@b.c'],
            vec['user@xn--bcher-kva.example'],
            vec['user@bücher.example'],
        ];
    }

    <<DataProvider('emailsThatPassOnBothRfcCompliantAndStrict')>>
    public function testEmailsThatPassOnBothRfcCompliantAndStrict(
        string $email,
    ): void {
        $this->passes(Rule::email()->rfcCompliant(), $email);

        $this->passes(Rule::email()->rfcCompliant(true), $email);
    }

    public function emailsThatFailOnBothRfcCompliantAndStrict(
    ): vec<vec<string>> {
        return vec[
            vec['invalid.@example.com'],
            vec['invalid@.example.com'],
            vec['.invalid@example.com'],
            vec['invalid@example.com.'],
            vec['some..dots@example.com'],
            vec['username@sub..example.com'],
            vec['test@example..com'],
            vec['test@@example.com'],
            vec['test👨‍💻@domain.com'],
            vec['username@domain-with-hyphen-.com'],
            vec['()<>[]:,;@example.com'],
            vec['@example.com'],
            vec['[test]@example.com'],
            vec['user@example.com:3000'],
            vec['"unescaped"quote@example.com'],
            vec['https://example.com'],
            vec['with\\escape@example.com'],
        ];
    }

    <<DataProvider('emailsThatFailOnBothRfcCompliantAndStrict')>>
    public function testEmailsThatFailOnBothRfcCompliantAndStrict(
        string $email,
    ): void {
        $this->fails(Rule::email()->rfcCompliant(), $email, vec[self::MESSAGE]);

        $this->fails(
            Rule::email()->rfcCompliant(true),
            $email,
            vec[self::MESSAGE],
        );
    }

    public function emailsThatPassOnBothRfcCompliantAndRfcCompliantStrict(
    ): vec<vec<string>> {
        return vec[
            vec['plainaddress@example.com'], // Simple valid address
            vec['joe.smith@example.io'], // Dotted local part with TLD
            vec['custom-tag+dev@example.org'], // Plus tag in local part
            vec['hyphens--@example.org'], // Hyphens in local part
            vec['underscore_name@example.co.uk'], // Underscore in local part
            vec[
                'underscores__@example.org',
            ], // Double underscores in local part
            vec['user@subdomain.example.com'], // Subdomain in domain part
            vec['numbers123@domain.com'], // Numbers in local part
            vec['john-doe@some-domain.com'], // Hyphenated domain
            vec['UPPERlower@example.org'], // Mixed case local part
            vec['dots.ok@sub.domain.io'], // Dots in local and subdomain
            vec[
                'some_email+tag@domain.dev',
            ], // Email with plus tag and underscore
            vec['a@b.c'], // Minimal email
            vec['user@xn--bcher-kva.example'], // Punycode domain (bücher)
            vec['user@bücher.example'], // Unicode domain
        ];
    }

    <<DataProvider('emailsThatPassOnBothRfcCompliantAndRfcCompliantStrict')>>
    public function testEmailsThatPassOnBothRfcCompliantAndRfcCompliantStrict(
        string $email,
    ): void {
        $this->passes(Rule::email()->rfcCompliant(), $email);

        $this->passes(Rule::email()->rfcCompliant(true), $email);
    }

    public function emailsThatFailWithNativeValidationAsciiPassUnicode(
    ): vec<vec<string>> {
        return vec[
            vec['déjà@example.com'],
            vec['测试@example.com'],
        ];
    }

    <<DataProvider('emailsThatFailWithNativeValidationAsciiPassUnicode')>>
    public function testEmailsThatFailWithNativeValidationAsciiPassUnicode(
        string $email,
    ): void {
        $this->fails(
            Rule::email()->withNativeValidation(),
            $email,
            vec[self::MESSAGE],
        );

        $this->passes(Rule::email()->withNativeValidation(true), $email);
    }

    public function emailsThatFailOnBothWithNativeValidationAsciiAndUnicode(
    ): vec<vec<string>> {
        return vec[
            vec['test@üñîçødé.com'], // Unicode domain
            vec['user@domain..com'], // Double dots in domain
            vec['test@.example.com'], // Domain starts with a dot
            vec['username@domain-with-hyphen-.com'],
            vec['пример@пример.рф'], // Cyrillic domain
            vec['例子@例子.公司'], // Chinese domain
            vec['name@123.123.123.123'], // Numeric domain
        ];
    }

    <<DataProvider('emailsThatFailOnBothWithNativeValidationAsciiAndUnicode')>>
    public function testEmailsThatFailOnBothWithNativeValidationAsciiAndUnicode(
        string $email,
    ): void {
        $this->fails(
            Rule::email()->withNativeValidation(),
            $email,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->withNativeValidation(true),
            $email,
            vec[self::MESSAGE],
        );
    }

    public function emailsThatPassBothWithNativeValidationAsciiAndUnicode(
    ): vec<vec<string>> {
        return vec[
            vec['user@example.com'],
            vec['user.name+tag@example.co.uk'],
            vec['joe_smith@example.org'],
            vec['user@[IPv6:2001:db8:1ff::a0b:dbd0]'],
            vec['test@xn--bcher-kva.com'], // Punycode for bücher.com
        ];
    }

    <<DataProvider('emailsThatPassBothWithNativeValidationAsciiAndUnicode')>>
    public function testEmailsThatPassBothWithNativeValidationAsciiAndUnicode(
        string $email,
    ): void {
        $this->passes(Rule::email()->withNativeValidation(), $email);

        $this->passes(Rule::email()->withNativeValidation(true), $email);
    }

    public function emailsThatFailWithNativeValidationAsciiPassRfcCompliant(
    ): vec<vec<string>> {
        return vec[
            vec['some(comment)@example.com'], // Comment in local part
            vec['tést@example.com'], // Accented local part
            vec['user@üñîçødé.com'], // Unicode domain
            vec['user@bücher.example'], // Unicode domain
            vec['"has space"@example.com'], // Quoted local part with space
            vec[
                '"escaped\\\"quote"@example.com',
            ], // Escaped quote inside quoted local part
            vec['test@localhost'], // Domain without TLD
            vec['test@example'], // Domain without TLD
            vec['пример@пример.рф'], // Cyrillic local and domain
            vec['例子@例子.公司'], // Chinese local and domain
            vec['name@123.123.123.123'], // Numeric domain
        ];
    }

    <<DataProvider('emailsThatFailWithNativeValidationAsciiPassRfcCompliant')>>
    public function testEmailsThatFailWithNativeValidationAsciiPassRfcCompliant(
        string $email,
    ): void {
        $this->fails(
            Rule::email()->withNativeValidation(),
            $email,
            vec[self::MESSAGE],
        );

        $this->passes(Rule::email()->rfcCompliant(), $email);
    }

    public function emailsThatPassWithNativeValidationAndRfcCompliant(
    ): vec<vec<string>> {
        return vec[
            vec['plainaddress@example.com'], // Simple valid address
            vec['joe.smith@example.io'], // Dot in local part
            vec['custom-tag+dev@example.org'], // Plus tag in local part
            vec['hyphens--@example.org'], // Double hyphen in local part
            vec['underscore_name@example.co.uk'], // Underscore in local part
            vec[
                'underscores__@example.org',
            ], // Double underscores in local part
            vec['user@subdomain.example.com'], // Subdomain in domain
            vec['numbers123@domain.com'], // Numbers in local part
            vec['john-doe@some-domain.com'], // Hyphen in domain
            vec['UPPERlower@example.org'], // Mixed-case local part
            vec['dots.ok@sub.domain.io'], // Subdomain with dot in local part
            vec[
                'some_email+tag@domain.dev',
            ], // Underscore and tag in local part
            vec['a@b.c'], // Minimal valid address
            vec[
                'user@xn--bcher-kva.example',
            ], // Punycode domain (bücher.example)
            vec['user_name+tag@example.io'], // Underscore with tag
            vec['UPPERCASE@EXAMPLE.IO'], // All uppercase local and domain
            vec['abc."test"@example.com'], // Mixed quoted/unquoted local part
            vec['name@[127.0.0.1]'], // IPv4 domain literal
            vec['user@[IPv6:::1]'], // IPv6 domain with unusual short form
            vec['a@[IPv6:2001:db8::1]'], // IPv6 domain normal form
            vec['user@[IPv6:2001:db8:1ff::a0b:dbd0]'], // Fully expanded IPv6
        ];
    }

    <<DataProvider('emailsThatPassWithNativeValidationAndRfcCompliant')>>
    public function testEmailsThatPassWithNativeValidationAndRfcCompliant(
        string $email,
    ): void {
        $this->passes(Rule::email()->withNativeValidation(), $email);

        $this->passes(Rule::email()->rfcCompliant(), $email);
    }

    public function emailsThatFailWithNativeValidationAndRfcCompliant(
    ): vec<vec<string>> {
        return vec[
            vec['test@@example.com'], // Multiple @ symbols
            vec['user@domain..com'], // Double dots in domain
            vec['.leadingdot@example.com'], // Leading dot in local part
            vec['with\\escape@example.com'], // Backslash in local part
            vec['@example.com'], // Missing local part
            vec['some)@example.com'], // Unmatched parenthesis in local part
            vec[' space@domain.com'], // Leading space in local part
            vec['user@domain:port.com'], // Colon in domain (mimics a port)
            vec['username@domain-with-hyphen-.com'],
            // Trailing hyphen in domain
        ];
    }

    <<DataProvider('emailsThatFailWithNativeValidationAndRfcCompliant')>>
    public function testEmailsThatFailWithNativeValidationAndRfcCompliant(
        string $email,
    ): void {
        $this->fails(
            Rule::email()->withNativeValidation(),
            $email,
            vec[self::MESSAGE],
        );

        $this->fails(Rule::email()->rfcCompliant(), $email, vec[self::MESSAGE]);
    }

    public function emailsThatPassNativeValidationFailRfcCompliantStrict(
    ): vec<vec<string>> {
        return vec[
            vec['abc."test"@example.com'], // Mixed quotes in local part
            vec[
                'name@[127.0.0.1]',
            ], // Local-part with domain-literal IPv4 address
            vec['user@[IPv6:2001:db8::1]'], // Domain-literal with normal IPv6
            vec[
                'user@[IPv6:2001:db8:1ff::a0b:dbd0]',
            ], // Domain-literal with full IPv6 address
            vec['"ab\\(c"@example.com'],
            // Quoted local part with escaped character
        ];
    }

    <<DataProvider('emailsThatPassNativeValidationFailRfcCompliantStrict')>>
    public function testEmailsThatPassNativeValidationFailRfcCompliantStrict(
        string $email,
    ): void {
        $this->passes(Rule::email()->withNativeValidation(), $email);

        $this->fails(
            Rule::email()->rfcCompliant(true),
            $email,
            vec[self::MESSAGE],
        );
    }

    public function emailsThatFailNativeValidationPassRfcCompliantStrict(
    ): vec<vec<string>> {
        return vec[
            vec[
                'пример@пример.рф',
            ], // Unicode domain in Cyrillic script
            vec['例子@例子.公司'], // Unicode domain in Chinese script
            vec['name@123.123.123.123'], // IP address in domain part
        ];
    }

    <<DataProvider('emailsThatFailNativeValidationPassRfcCompliantStrict')>>
    public function testEmailsThatFailNativeValidationPassRfcCompliantStrict(
        string $email,
    ): void {
        $this->fails(
            Rule::email()->withNativeValidation(),
            $email,
            vec[self::MESSAGE],
        );

        $this->passes(Rule::email()->rfcCompliant(true), $email);
    }

    public function emailsThatPassBothNativeValidationAndRfcCompliantStrict(
    ): vec<vec<string>> {
        return vec[
            vec['user@example.com'], // Simple, valid email
            vec[
                'joe.smith+dev@example.co.uk',
            ], // Plus-tagged email with subdomain TLD
            vec['user!#$%&\'*+/=?^_`{|}~@example.com'],
            // Unusual valid characters in local part
        ];
    }

    <<DataProvider('emailsThatPassBothNativeValidationAndRfcCompliantStrict')>>
    public function testEmailsThatPassBothNativeValidationAndRfcCompliantStrict(
        string $email,
    ): void {
        $this->passes(Rule::email()->withNativeValidation(), $email);

        $this->passes(Rule::email()->rfcCompliant(true), $email);
    }

    public function emailsThatFailBothNativeValidationAndRfcCompliantStrict(
    ): vec<vec<string>> {
        return vec[
            vec['test@@example.com'], // Multiple @
            vec['.leadingdot@example.com'], // Leading dot in local part
            vec['user@domain..com'], // Double dots in domain
            vec['test@'], // Missing domain
            vec['abc"quote@example.com'], // Unescaped quote in local part
            vec['some(comment)@example.com'], // Local part comment
            vec['"has space"@example.com'], // Quoted local part with space
            vec['user@domain(comment)'], // Comment in domain
            vec[
                'user@[127.0.0.1(comment)]',
            ], // Comment in domain-literal IPv4 address
            vec[
                'some((double))comment@example.com',
            ], // Nested comment in local part
            vec[
                '"test\\\"quote"@example.com',
            ], // Escaped quote in quoted local part
            vec['" leading.space"@example.com'],
            // Leading space in quoted local part
        ];
    }

    <<DataProvider('emailsThatFailBothNativeValidationAndRfcCompliantStrict')>>
    public function testEmailsThatFailBothNativeValidationAndRfcCompliantStrict(
        string $email,
    ): void {
        $this->fails(
            Rule::email()->withNativeValidation(),
            $email,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->rfcCompliant(true),
            $email,
            vec[self::MESSAGE],
        );
    }

    public function testCombiningRules(): void {
        $this->passes(
            (new Email())->rfcCompliant(true)->preventSpoofing(),
            'test@example.com',
        );

        $this->passes(
            Rule::email()->rfcCompliant(true)->preventSpoofing(),
            'test@example.com',
        );

        $this->passes(
            (new Email())->preventSpoofing(),
            'test👨‍💻@domain.com',
        );

        $this->passes(
            Rule::email()->preventSpoofing(),
            'test👨‍💻@domain.com',
        );

        $this->fails(
            (new Email())->preventSpoofing()->rfcCompliant(),
            'test👨‍💻@domain.com',
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->preventSpoofing()->rfcCompliant(),
            'test👨‍💻@domain.com',
            vec[self::MESSAGE],
        );

        $spoofingEmail = "admin@exam\u{0440}le.com";

        $this->passes((new Email())->rfcCompliant(), $spoofingEmail);

        $this->passes(Rule::email()->rfcCompliant(), $spoofingEmail);

        $this->fails(
            (new Email())->rfcCompliant()->preventSpoofing(),
            $spoofingEmail,
            vec[self::MESSAGE],
        );

        $this->fails(
            Rule::email()->rfcCompliant()->preventSpoofing(),
            $spoofingEmail,
            vec[self::MESSAGE],
        );
    }

    public function testItCanSetDefaultUsing(): void {
        self::assertInstanceOf(Email::class, Email::default());

        $spoofingEmail = "admin@exam\u{0440}le.com";

        $this->passes(Email::default(), $spoofingEmail);

        Email::defaults(() ==> (new Email())->preventSpoofing());

        $this->fails(Email::default(), $spoofingEmail, vec[self::MESSAGE]);

        Email::defaults(() ==> Rule::email()->rfcCompliant());

        $this->passes(Email::default(), $spoofingEmail);

        Email::defaults(() ==> Rule::email()->preventSpoofing());

        $this->fails(Email::default(), $spoofingEmail, vec[self::MESSAGE]);
    }

    public function testValidationMessages(): void {
        Email::defaults(() ==> Rule::email()->preventSpoofing());

        $spoofingEmail = "admin@exam\u{0440}le.com";

        $this->fails(Email::default(), $spoofingEmail, vec[self::MESSAGE]);

        $this->fails(
            Email::default(),
            $spoofingEmail,
            vec[self::MESSAGE],
            'The :attribute must be a valid email address.',
        );

        $this->fails(
            Email::default(),
            $spoofingEmail,
            vec[
                'Please check the entered '.
                self::ATTRIBUTE_REPLACED.
                ', it must be a valid email address, '.
                $spoofingEmail.
                ' given.',
            ],
            'Please check the entered :attribute, it must be a valid email address, :input given.',
        );

        $this->fails(
            Email::default(),
            $spoofingEmail,
            vec['Plain text value'],
            'Plain text value',
        );
    }

    <<__Override>>
    protected function tearDown(): void {
        Email::$defaultCallback = null;
    }
}

<<__EntryPoint>>
async function laravel_validation_email_rule_test(): Awaitable<void> {
    await (new ValidationEmailRuleTest())->run();
}
