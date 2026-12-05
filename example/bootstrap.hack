namespace App;

function load_app(): void {
  require_once __DIR__.'/../bootstrap.hack';
  \Lara\load_framework();
  require_once __DIR__.'/../generated/users.hack';
  require_once __DIR__.'/../generated/posts.hack';
  require_once __DIR__.'/app.hack';
}
