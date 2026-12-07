namespace Laravel\Slack;

use namespace Laravel\Slack\_Private;
// A menu of the workspace's users. The picked user is the interaction's
// selectedUser.
final class UsersSelect implements \Laravel\Slack\Element {
    public function __construct(
        public \Laravel\Slack\Action $action,
        public string $placeholder = '',
    ) {}
    public function element(): dict<string, mixed> {
        return self::picker('users_select', $this->placeholder, $this->action);
    }

    public static function picker(
        string $kind,
        string $placeholder,
        \Laravel\Slack\Action $action,
    ): dict<string, mixed> {
        $menu = dict[
            'type' => $kind,
            'action_id' => \Laravel\Slack\Action::pickerID($action),
        ];
        if ($placeholder !== '')
            $menu['placeholder'] = _Private\plain($placeholder);
        return $menu;
    }
}
