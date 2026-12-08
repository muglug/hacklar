namespace HackCompat\Validation;

// An object Validator::after() runs after validation. Laravel takes any
// invokable object, or an object with an after($validator) method; Hack
// cannot invoke objects or test for methods, so such objects implement
// this interface.
interface AfterRule {
    // Run after the validation rules.
    public function after(\Illuminate\Validation\Validator $validator): void;
}
