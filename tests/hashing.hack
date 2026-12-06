namespace Hacklar\Test;

use namespace HH\Lib\Str;
use namespace Illuminate\Hashing;

<<__EntryPoint>>
function hashing_tests(): void {
    $hasher = new Hashing\BcryptHasher(dict['rounds' => 4]);
    $contract = $hasher;
    $hash = $contract->make('password');
    $info = $contract->info($hash);
    invariant(
        ($info['algoName'] ?? null) === 'bcrypt' &&
            ($info['options'] ?? null) === dict['cost' => 4] &&
            \password_verify('password', $hash) &&
            $contract->check('password', $hash) &&
            !$contract->check('wrong', $hash) &&
            !$contract->check('password', null) &&
            !$contract->check('password', ''),
        'Bcrypt implements the PHP hashing contract and native hash format',
    );
    $override = $hasher->make('password', dict['rounds' => 5]);
    invariant(
        $hasher->needsRehash($override) &&
            !$hasher->needsRehash($override, dict['rounds' => 5]) &&
            !$hasher->needsRehash($hash) &&
            $hasher->verifyConfiguration($hash) &&
            !$hasher->verifyConfiguration($override) &&
            !$hasher->verifyConfiguration('invalid'),
        'Per-call rounds and configuration verification follow PHP',
    );
    $hasher->setRounds(5);
    invariant(
        !$hasher->needsRehash($override) &&
            $hasher->verifyConfiguration($hash) &&
            $hasher->verifyConfiguration($override),
        'setRounds mutates the default cost and accepts lower-cost hashes',
    );
    $strict = new Hashing\BcryptHasher(dict['rounds' => 4, 'verify' => true]);
    invariant(
        !$strict->check('password', null) &&
            !$strict->check('password', '') &&
            $strict->check('password', $hash) &&
            !$hasher->check('password', 'invalid'),
        'Algorithm verification is optional and missing hashes return false',
    );
    $rejected = false;
    try {
        $strict->check('password', 'invalid');
    } catch (\RuntimeException $_) {
        $rejected = true;
    }
    invariant($rejected, 'Algorithm verification rejects incompatible hashes');
    $limited = new Hashing\BcryptHasher(dict['rounds' => 4, 'limit' => 3]);
    invariant(
        $limited->check('abc', $limited->make('abc')),
        'The configured byte limit is inclusive',
    );
    $rejected = false;
    try {
        $limited->make('abcd');
    } catch (\InvalidArgumentException $_) {
        $rejected = true;
    }
    invariant($rejected, 'Configured byte limits reject longer input');
    $unlimited = new Hashing\BcryptHasher(dict['rounds' => 4, 'limit' => 0]);
    $long = Str\repeat('x', 80);
    invariant(
        $unlimited->check($long, $unlimited->make($long)) &&
            (new Hashing\BcryptHasher(dict['rounds' => 4]))->check(
                $long,
                $unlimited->make($long),
            ),
        'The framework adds no implicit 72-byte input limit',
    );
    \printf("Hashing parity checks passed\n");
}
