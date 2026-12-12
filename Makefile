HH_BIN ?= hh
HHVM_BIN ?= hhvm
HAKANA_BIN ?= ../hakana/target/release/hakana
export HHVM_BIN HAKANA_BIN

HHBC_FLAGS = -vRepo.Authoritative=true -vRepo.Path="$(CURDIR)/build/hhvm.hhbc" -vServer.SourceRoot="$(CURDIR)"

.PHONY: verify check-format check-hh check-hakana test test-models test-runtime test-sqlite test-http test-mysql models tables hhbc migrate serve serve-built worker-built dev-backend

verify: check-format check-hh check-hakana test

models:
	bin/models

tables:
	bin/models --tables-only

hhbc check-format check-hh check-hakana test-models: tables

hhbc:
	mkdir -p build
	"$(HHVM_BIN)" --hphp --input-dir . --output-dir build --dir third-party/xhp-lib/src --dir src --dir packages/hacklar-extensions/src --dir generated --dir example --dir tests --inputs artisan.hack

migrate: hhbc
	"$(HHVM_BIN)" $(HHBC_FLAGS) artisan.hack migrate --force

serve: hhbc
	$(MAKE) serve-built

serve-built:
	"$(HHVM_BIN)" -m server $(HHBC_FLAGS) -vServer.Type=proxygen -vServer.IP=127.0.0.1 \
		-vServer.Port=8080 -vAdminServer.Port=0 -vServer.GlobalDocument=/example/public/index.php

worker-built:
	"$(HHVM_BIN)" $(HHBC_FLAGS) artisan.hack queue:work

dev-backend: hhbc
	INERTIA_DEV=1 ./node_modules/.bin/concurrently --kill-others --names web,queue "npm:dev:serve" "npm:dev:worker"

check-format:
	@# Hakana prints unformatted paths and exits successfully when it finds them.
	@files=$$("$(HAKANA_BIN)" format --check-formatting src packages generated example tests third-party artisan.hack) && \
		if [ -n "$$files" ]; then printf 'Files needing hakana format:\n%s\n' "$$files"; exit 1; fi
	@for fixture in tests/invalid/*.hack.bad tests/invalid-hh/*.hack.bad; do \
		"$(HAKANA_BIN)" format < "$$fixture" | diff -u "$$fixture" - || exit 1; \
	done

check-hh:
	"$(HH_BIN)" check .
	HH_BIN="$(HH_BIN)" tests/type-errors hh

check-hakana:
	"$(HAKANA_BIN)" analyze --standalone --no-cache
	tests/type-errors hakana

test: test-models test-runtime

test-models:
	bin/laravel-parity --check
	bin/scaffold --check
	bin/migration --check
	bin/models --check
	bin/models --check --no-tables --source tests/fixtures/relations --output tests/fixtures/relations/generated
	bin/models --check --no-tables --source tests/fixtures/soft_deletes --output tests/fixtures/soft_deletes/generated
	bin/relation-forwarding --check
	bin/request-forwarding --check
	bin/schedule-forwarding --check
	bin/redis-commands --check
	bin/facades --check
	bin/controller-actions --check --output tests/fixtures/controllers/ControllerActions.hack tests/fixtures/controllers
	bin/job-codecs --check
	bin/job-codecs --check --source tests --output tests/fixtures/job_codecs/generated --namespace TestJobCodecs
	bin/job-codecs --errors tests/invalid-job-codecs
	python3 tests/models.py
	python3 tests/parity_audit.py
	python3 tests/parity_types.py

test-runtime: test-sqlite test-http

test-sqlite: hhbc
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel_parity.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/auth_access.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/validation_exception.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/precognition.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/container.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/hashing.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_instances.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_relations.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_aggregates.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_whole_writes.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_scopes.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/query_builder.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/pagination_links.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_lookup.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_soft_deletes.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_guarding.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_timestamps.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_upserts.hack
	DB_CONNECTION=sqlite APP_KEY=0123456789abcdef0123456789abcdef APP_PREVIOUS_KEYS=fedcba9876543210fedcba9876543210 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/encrypted_models.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/encryption.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/encryption_provider.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/signed.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/foundation_bootstrap.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/maintenance_mode.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/maintenance_commands.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/deferred_providers.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/provider_manifest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/provider_manifest_cache.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/deferred_provider_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/http_kernel.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/http_lifecycle.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/middleware_configuration.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/telemetry.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/session.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/integration.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/migrations.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/client.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/slack.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/conditionable.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/collection.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/log_context.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/event_dispatcher.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/database_connection.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/validated_input.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/validation_rules.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/resource_routes.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/controller_actions.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/route_middleware.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/route_groups.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/url_generation.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/pipeline.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/http_client_parity.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/http_client_factory.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/http_client_groups.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/http_client_middleware.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/inertia_testing.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/mail_delivery.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/notifications.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/social.hack
	DB_CONNECTION=sqlite LARA_NESTED_MEMBER_TRANSPORT=database "$(HHVM_BIN)" $(HHBC_FLAGS) tests/nested_batches.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/cache.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/head.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/vite_assets.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/features.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/search.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/schedule.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/schedule_lifecycle.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/schedule_runner.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/errors.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/request_input.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/request_headers.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/packages.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/cookies.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/environment.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/filesystem_adapter.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/LimitTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheRateLimiterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/RateLimiterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cookie/CookieTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Config/RepositoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Encryption/EncrypterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Hashing/HasherTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pipeline/PipelineTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pipeline/HubTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportConditionableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTappableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/LotteryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/ValidatedInputTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportFluentTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthAccessResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthAccessGateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthTokenGuardTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/PrecognitionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Filesystem/FilesystemTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/DebouncedJobTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RoutingUrlGeneratorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Session/DatabaseSessionHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Auth/AuthenticationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthGuardTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthDatabaseUserProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthEloquentUserProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthorizeMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RouteUriTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RoutingSortedMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RoutingResponseFactoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/OutputStyleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationValidatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationExceptionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationFilterEmailValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpUploadedFileTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpFileTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportInteractsWithDataTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationArrayMaintenanceModeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationViteFontsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationViteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationExceptionsHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationDevCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationDevCommandsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationAuthorizesRequestsTraitTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationCacheBasedMaintenanceModeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationDocsCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationDevListCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/DevCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/ChannelListCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/ServeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/ServeCommandLogParserTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Http/Middleware/TransformsRequestTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/Middleware/HandleCorsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTimeboxTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportMessageBagTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RoutingRouteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RouteCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RouteRegistrarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RoutingControllerAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Support/Providers/RouteServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/PreparesForDispatchTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationPackageManifestTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/FoundationServiceProvidersTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Configuration/WithCommandRoutingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationProviderRepositoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationApplicationBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationAuthenticationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/Console/RouteListCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/ExceptionHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/FrameworkClassPortsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Http/Middleware/PreventStaleDatabaseReadsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Session/AuthenticateSessionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RouteBindingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/ImplicitRouteBindingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/ImplicitBackedEnumRouteBindingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Log/LogLoggerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Log/JsonFormatterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Log/LogManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Log/ContextTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportStrTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportArrTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportStringableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportPluralizerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportNumberTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportHtmlStringTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/ConfigurationUrlParserTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportNamespacedItemResolverTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportViewErrorBagTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportJsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportBenchmarkTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportBinaryCodecTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Http/Middleware/TrimStringsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Http/Middleware/ConvertEmptyStringsToNullTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/PaginatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/LengthAwarePaginatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/CursorPaginatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/CursorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/UrlWindowTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/PaginatorResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/CursorResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Translation/TranslationFileLoaderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Translation/TranslationMessageSelectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Translation/TranslationTranslatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Filesystem/FilesystemTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Filesystem/JoinPathsHelperTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Filesystem/FilesystemManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Filesystem/FilesystemAdapterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportLazyCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportLazyCollectionIsLazyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportUriTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportFacadeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportFacadesEventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportFacadesHttpTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportFacadesQueueTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SleepTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/OnceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportNodePackageManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTestingBusFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTestingQueueFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTestingNotificationFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTestingEventFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportTestingMailFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/ArraySessionHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/CacheBasedSessionHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/EncryptedSessionStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/FileSessionHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/SessionManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/SessionStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Process/ProcessTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheArrayStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheNullStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheApcStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheFileStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheDatabaseStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheRedisStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheRepositoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheMemoizedStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheMemcachedStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheMemcachedLockTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheMemcachedConnectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/MemoizedTaggedCacheTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheTaggedCacheTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheSessionStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/ClearCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/ConcurrencyLimiterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Redis/RedisEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Redis/RedisManagerExtensionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpRequestTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpJsonResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpRedirectResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpMimeTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpTestingFileFactoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/HttpClientTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationFormRequestTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationFormRequestModelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationApplicationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Events/EventsDispatcherTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Events/EventsSubscriberTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Events/QueuedEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Events/QueuedClosureListenerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Events/BroadcastedEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueRoutesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueuePauseResumeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueWorkerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueWorkerPoppedJobTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueSyncQueueTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueDatabaseQueueIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/DatabaseFailedJobProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/FileFailedJobProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/DatabaseUuidFailedJobProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationInRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationNotInRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationEnumRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationPasswordRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRequiredIfTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRequiredUnlessRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationProhibitedIfTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationProhibitedUnlessRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationExcludeIfTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationExcludeUnlessRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationDimensionsRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationEmailRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationDateRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationNumericRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationStringRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationArrayRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationArrayKeysRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationInArrayRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationInArrayKeysTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRuleContainsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRuleDoesntContainTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationAnyOfRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRuleParserTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationExistsRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationUniqueRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationFileRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationImageFileRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationInvokableRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidatorAfterRuleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationAddFailureTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRuleCanTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Scheduling/CacheEventMutexTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Scheduling/CacheSchedulingMutexTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Scheduling/EventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Scheduling/FrequencyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Scheduling/ScheduleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Scheduling/ScheduleWorkCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/ConsoleEventSchedulerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/ConsoleScheduledEventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/ScheduleListCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/EnvironmentEncryptCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/EnvironmentDecryptCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/EnvironmentEncryptIncrementalCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailMessageTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailMailerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailMailableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailMailableAssertionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailMailableDataTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailMailableHeadersTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailableAlternativeSyntaxTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailableQueuedTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/AttachmentTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/AttachableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Bus/BusBatchTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Bus/BusBatchableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Bus/BusPendingBatchTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Bus/BusPendingDispatchTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/PruneBatchesCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/RetryBatchCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/JobChainingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/InteractsWithQueueTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueExceptionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueAttributesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueRetryForAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/FailoverQueueTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueSqsQueueTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueClearCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueForgetFailedCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/ListFailedCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueRetryCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/SkipMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/ReleaseMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/FailOnExceptionMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/RateLimitedTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/WithoutOverlappingJobsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/WorkCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/ThrottlesExceptionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/QueueRestartCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Bus/BusDispatcherTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/QueuedListenersTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/SkipIfBatchCancelledTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/RenderingMailWithLocaleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/SendingMailWithLocaleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Notifications/SendingNotificationsWithLocaleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Events/DeferEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Events/ShouldDispatchAfterCommitEventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueListFailedCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailResendTransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailSesTransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailSesV2TransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailCloudflareTransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasManyThroughIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasOneThroughIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasOneThroughOfManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentPivotTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentPolymorphicRelationsIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentMorphToTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBuilderCreateOrFirstTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentRelationshipsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyWherePivotClosureTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/EloquentHasOneOrManyDeprecationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConcernsHasAttributesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentInverseRelationHasManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentBelongsToManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentWhereHasMorphTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentRelationEagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentHasOneIsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentBelongsToTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentUniqueStringPrimaryKeysTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPrunableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMassPrunableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseEloquentBroadcastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentWhereHasTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentFactoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseCustomCastsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentAsBinaryCastTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentAsVectorCastTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/ModelInspectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentModelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentWithAttributesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentWithCastsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentEagerLoadingLimitTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphLazyEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasOneOfManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/PaginatorLoadMorphTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/CursorPaginatorLoadMorphTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseQueryBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseQueryBuilderClausesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelLoadCountTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelLoadSumTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelLoadMaxTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelLoadMinTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPushTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/QueryBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelRelationAutoloadTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/ModelSerializationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/CallQueuedHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentSoftDeletesIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ViewEngineResolverTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ViewFileViewFinderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ViewFactoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ViewTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ViewComponentTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ComponentTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/ViewComponentAttributeBagTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/View/Concerns/ManagesStacksTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/views.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/AnyOfTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/ArrayTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/BooleanTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/DeserializerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/IntegerTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/NumberTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/ObjectTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/SerializerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/StringTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/TypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/UnionTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/JsonSchema/ValidationRulesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Image/Drivers/GdDriverTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Image/Drivers/ImagickDriverTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Image/ImageManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Image/ImageTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/View/ComponentsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/ResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/Resources/Json/ResourceCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/Resources/JsonApi/JsonApiRequestTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/Resources/JsonApi/JsonApiResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/Resources/JsonApi/JsonApiCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/BroadcasterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/BroadcastEventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/PusherBroadcasterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/RedisBroadcasterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Broadcasting/BroadcastManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/MailManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/UsePusherChannelsNamesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationActionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationBroadcastChannelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationChannelManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationDatabaseChannelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationMailMessageTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationMessageTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationRoutesNotificationsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationSendQueuedNotificationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Notifications/NotificationSenderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/AboutCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/KernelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Console/RouteListCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/CastMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ClassMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ComponentMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ConsoleMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/EnumMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/EventMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ExceptionMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/InterfaceMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/JobMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/JobMiddlewareMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ListenerMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/MailMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ModelMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ObserverMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ChannelMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/NotificationMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/NotificationTableCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/SessionTableCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/PolicyMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ProviderMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/RequestMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ResourceMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/RuleMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/TestMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/TraitMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ViewMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/ControllerMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/MiddlewareMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSchemaBlueprintTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMySqlSchemaGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMariaDbSchemaGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSQLiteSchemaGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMySqlProcessorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSQLiteProcessorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSchemaBuilderIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSqliteSchemaStateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/DatabaseSqliteSchemaBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/DatabaseSchemaBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/TableGuesserTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationRepositoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationCreatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationInstallCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationMigrateCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationRollbackCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationRefreshCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigrationMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSeederTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/SeedCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/PruneCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConnectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MigratorEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EventConnectionEstablishedTest.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigratorIntegrationTest.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/ConnectionThreadsCountTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/process.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/inline_queue.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/event_broadcasts.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_lease.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_retry.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_tokens.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_stores.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_memory.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_testing.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_fakes.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_step_testing.hack
	DB_CONNECTION=sqlite "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_typed_tokens.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/cloud_dashboard.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/job_policy.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/job_codecs.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/bus_dispatcher.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/job_models.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/console_testing.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_worker.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_worker_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_delivery_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/sync_delivery_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_enqueue_events.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/failed_job_provider.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_worker_timeouts.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/AssertTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/SeeInHtmlTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/Fluent/AssertTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/TestResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/AssertRedirectToRouteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/AssertRedirectToSignedRouteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/AssertRedirectToActionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/Concerns/InteractsWithContainerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/Concerns/InteractsWithViewsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/Concerns/MakesHttpRequestsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/DatabaseMigrationsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/DatabaseTransactionsManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/DatabaseTruncationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/InteractsWithTestCaseLifecycleTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/RefreshDatabaseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationInteractsWithDatabaseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/Traits/CanConfigureMigrationCommandsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/WormholeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Testing/ArtisanCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthPasswordBrokerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthDatabaseTokenRepositoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthPasswordBrokerManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthListenersSendEmailVerificationNotificationHandleFunctionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Middleware/PrefersJsonResponsesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Middleware/CacheTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Http/Middleware/ValidatePathEncodingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/RouteRedirectTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/MiddlewareAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/WithoutMiddlewareAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/HasMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/AuthorizeMiddlewareAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/FallbackRouteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/FluentRoutingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/ConsoleParserTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/ConsoleApplicationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/SignalsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/PromptsForMissingInputTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/CacheCommandMutexTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/CommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/CommandMutexTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationEnvironmentDetectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Bootstrap/LoadEnvironmentVariablesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Concurrency/ConcurrencyTest.hack
	python3 tests/console.py
	python3 tests/ticks.py
	python3 tests/aws_credentials.py
	python3 tests/cloud_queue.py
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/ContainerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/ContainerExtendTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/ContainerTaggingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/ContextualBindingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/ContextualAttributeBindingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/ResolvingCallbackTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/AfterResolvingAttributeCallbackTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/RewindableGeneratorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Container/UtilTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/QueueTableCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/QueueFailedTableCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/QueueBatchesTableCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/CacheTableCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationFactoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationDatabasePresenceVerifierTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/CallQueuedClosureTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Queue/QueueListenerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Mail/MailServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/RepositoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/NoLockTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/MemoizedStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/ScheduleGroupTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/CallbackEventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/SubMinuteSchedulingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/ScheduleRunCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/QueuePauseCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/ScheduleTestCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Translation/TranslatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/PluralizerPortugueseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Events/EventFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/MailLogTransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/DatabaseCacheFunnelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/CommandManualFailTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheFailoverStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/CallbackSchedulingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/JobSchedulingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/CommandDurationThresholdTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/RequestDurationThresholdTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationPrimaryAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Validation/RequestValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Validation/ValidatorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Notifications/SendingNotificationsViaAnonymousNotifiableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/SupportMailTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/FacadesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationInteractsWithTimeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/Concerns/InteractsWithIOTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/ThrottleRequestsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Session/SessionPersistenceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cookie/CookieTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/UrlSigningTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Middleware/PreventRequestForgeryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Configuration/ExceptionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Session/CookieSessionHandlerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/SupportMaintenanceModeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Log/LoggingIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/ArrayCacheFunnelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/FileCacheFunnelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/FileCacheLockTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/FailoverStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthHandlesAuthorizationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/ManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/MultipleInstanceManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/SimpleRouteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/ResponsableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/RouteApiResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/RouteSingletonTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/QueueFakeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Events/ListenerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Middleware/TrimStringsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Encryption/EncryptionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cookie/Middleware/AddQueuedCookiesToResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cookie/Middleware/EncryptCookiesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Bus/QueueableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Validation/Rules/EmailValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Validation/Rules/PasswordValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Validation/Rules/DateFormatValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationRuleBuilderMethodTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationForEachTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/DeferredCallbackTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/ResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/JsonResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/RouteCanBackedEnumTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/MarkdownResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/MailFailoverTransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/MailRoundRobinTransportTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/QueueSizeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/QueueDelayTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Bus/DispatcherTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Testing/Concerns/MakeHttpRequestsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/PreviousUrlTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/SchedulePauseCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/ScheduleResumeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/Scheduling/ScheduleInterruptCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/ConsoleApplicationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/CallCommandsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/CommandEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/UniqueJobSchedulingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Validation/ValidationNotPwnedVerifierTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Broadcasting/SendingBroadcastsViaAnonymousEventTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/PromptsValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/GeneratorCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Console/PromptsAssertionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Auth/GatePolicyResolutionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Auth/Middleware/RedirectIfAuthenticatedTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Auth/ForgotPasswordTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Auth/ForgotPasswordWithoutDefaultRoutesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Auth/Middleware/RequirePasswordTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Notifications/SendingMailNotificationsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/AttachingFromStorageTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Mail/SendingQueuedMailTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/AblyBroadcasterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/Ably2BroadcasterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/MercureChannelEncrypterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/CachingTokenProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Broadcasting/MercureBroadcasterTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheStorageStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Session/SessionServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/ExceptionsFacadeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Configuration/MiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/MaintenanceModeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/EnsureEmailIsVerifiedTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/RedirectIfAuthenticatedMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Configuration/PrefersJsonTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Configuration/PrefersJsonDisabledTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/UniqueJobTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/JobEncryptionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Middleware/TrustProxiesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Auth/AuthenticateMiddlewareTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/FoundationHelpersTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/FoundationHelpersTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/Middleware/PreventRequestForgeryExceptTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Routing/RoutingRedirectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Testing/Console/ConfigShowCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Console/OptimizeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Console/OptimizeClearCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Support/Providers/RouteServiceProviderHealthTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Http/KernelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Support/SupportHelpersTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Support/StorageFacadeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Filesystem/ServeFileTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Filesystem/StorageTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Console/CommandTrapTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/EventStreamResponseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Console/ClosureCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseTransactionsManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseTransactionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseQueryExceptionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConnectionFactoryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseManagerTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseQueryGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSQLiteQueryGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMySqlQueryGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMariaDbQueryGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseTransactionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentUpdateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentDeleteTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentWhereTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/QueryBuilderWhereLikeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentAggregateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelRefreshTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPaginateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelScopeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelWithoutEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentCollectionFreshTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentTouchParentWithGlobalScopeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentHasManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentWithCountTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/UniqueConstraintViolationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/EscapeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/DatabaseSqliteIndexHintTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/DatabaseSqliteConnectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentTimestampsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSoftDeletingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSoftDeletingScopeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMariaDbProcessorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSQLiteBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMySqlBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMariaDbBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelImmutableDateCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentLazyEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelCustomEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseExplainTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/QueryBuilderUpdateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelLoadMissingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentCollectionLoadCountTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConcernsBuildsQueriesTraitTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseProcessorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseAbstractSchemaGrammarTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyChunkByIdTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyEachByIdTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyLazyByIdTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphOneIsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphToIsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphToTouchesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphToLazyEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphCountLazyEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphCountEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphToSelectTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphToEagerLoadTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphConstrainTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMorphToGlobalScopesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentGlobalScopesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentLocalScopesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentMorphOneOfManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentPolymorphicIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasOneTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentMorphTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentCursorPaginateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelStringCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelJsonCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/QueryingWithEnumsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentComparesRelatedModelsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentHasOneOfManyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentStrictLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelDecimalCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasManyCreateOrFirstTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasManyThroughCreateOrFirstTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyOrFailTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManySyncReturnValueTypeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyWithoutTouchingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyPivotEnumKeyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyExpressionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentInverseRelationHasOneTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentStrictMorphsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConcernsPreventsCircularRecursionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConnectionLostTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/QueryDurationThresholdTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentRelationRestoreOrCreateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelDateCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/AfterQueryTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelHashedCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/ConnectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentNamedScopeAttributeTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentTransactionWithAfterCommitTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentTransactionWithAfterCommitUsingDatabaseTransactionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentTransactionWithAfterCommitUsingRefreshDatabaseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentTransactionWithAfterCommitUsingRefreshDatabaseOnMultipleConnectionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentTransactionWithAfterCommitUsingDatabaseMigrationsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentCollectionQueueableTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentResourceModelTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPivotWithoutTimestampTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyCreateOrFirstTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentThroughTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentCollectionLoadMissingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentMultiDimensionalArrayEagerLoadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelEncryptedDirtyTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelEncryptedCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseConnectionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MigrationServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasOneOrManyWithAttributesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentHasOneOrManyWithAttributesPendingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyWithAttributesTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyWithAttributesPendingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentRelationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentModelEnumCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentHasManyThroughTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/SchemaBuilderSchemaNameTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManyAggregateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPivotEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPivotTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentPivotSerializationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/EloquentCustomPivotCastTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/EloquentModelConnectionsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentBelongsToManySyncTouchesParentTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/FactoryMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/SeederMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseSchemaBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/RefreshCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MigrateWithRealpathTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseTruncationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/Console/MigrateFreshCommandWithJournalModeWalTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/SchemaStateTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseCacheStoreTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseLockTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConnectorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentRelationNoConstraintsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentIntegrationWithTablePrefixTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseEloquentResourceCollectionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/SchemaBuilderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/Sqlite/DatabaseSchemaBlueprintTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseEloquentModelAttributeCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/EloquentModelCustomCastingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/JsonResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Resources/JsonApi/JsonApiResourceTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Resources/JsonApi/RelationResolverTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/HttpClientTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Validation/Rules/FileValidationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Foundation/Testing/Concerns/InteractsWithAuthenticationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/PaginatorLoadMorphCountTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Pagination/CursorPaginatorLoadMorphCountTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Pipeline/PipelineTransactionTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Routing/ImplicitModelRouteBindingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/LazilyRefreshDatabaseTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Foundation/Testing/LazilyRefreshDatabaseWithoutMigrationEventsTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/JobDispatchingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Generators/MigrateMakeCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Migration/StatusCommandTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Container/BuildableIntegrationTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Filesystem/FilesystemServiceProviderTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Http/Middleware/VitePreloadingTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Migration/MigratorTest.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Image/ImageTest.hack

test-http: hhbc
	python3 tests/http_server.py

test-mysql: hhbc
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_instances.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_relations.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_aggregates.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_scopes.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/query_builder.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_soft_deletes.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_events.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_timestamps.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_upserts.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/model_lookup.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/cache.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/schedule_lifecycle.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/job_models.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/nested_batches.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_worker_events.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_delivery_events.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/sync_delivery_events.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_enqueue_events.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/failed_job_provider.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_worker_timeouts.hack
	DB_CONNECTION=mysql APP_KEY=0123456789abcdef0123456789abcdef APP_PREVIOUS_KEYS=fedcba9876543210fedcba9876543210 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/encrypted_models.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/session.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/integration.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_retry.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_lease.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/workflow_typed_tokens.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMigratorIntegrationTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/ConnectionThreadsCountTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/QueryBuilderTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/UniqueConstraintViolationTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/TimestampTypeTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/DatabaseExplainTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMySQLSchemaBuilderTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseMariaDbSchemaBuilderTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/EscapeTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/DatabaseMySqlConnectionTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/DatabaseEmulatePreparesMySqlConnectionTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/FulltextTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/DatabaseMySqlSchemaBuilderTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/DatabaseMySqlSchemaBuilderAlterTableWithEnumTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/JoinLateralTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/DatabaseEloquentMySqlIntegrationTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MySql/EloquentCastTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/EscapeTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/DatabaseMariaDbConnectionTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/DatabaseEmulatePreparesMariaDbConnectionTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/FulltextTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/DatabaseMariaDbSchemaBuilderTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/DatabaseEloquentMariaDbIntegrationTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/EloquentCastTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/MariaDb/JsonLikeTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Database/DatabaseConnectorTest.hack
	DB_CONNECTION=mysql "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Database/SchemaBuilderTest.hack

.PHONY: test-redis
test-redis: hhbc
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/redis.hack
	DB_CONNECTION=sqlite TEST_QUEUE_DELIVERY_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_delivery_events.hack
	DB_CONNECTION=sqlite TEST_QUEUE_ENQUEUE_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_enqueue_events.hack
	DB_CONNECTION=sqlite TEST_FAILED_QUEUE_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/failed_job_provider.hack
	DB_CONNECTION=sqlite TEST_QUEUE_TIMEOUT_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/queue_worker_timeouts.hack
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/redis_throttle.hack
	TEST_CACHE_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheRedisStoreTest.hack
	TEST_CACHE_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheRedisTaggedCacheTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Redis/ConcurrentLimiterTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Redis/DurationLimiterTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Redis/RedisConnectionTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/RedisQueueTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/ThrottlesExceptionsWithRedisTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/RedisCacheFunnelTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/RedisCacheLockTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/RedisCacheIntegrationTest.hack
	TEST_CACHE_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Cache/CacheRedisTaggedCacheReadTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/RedisStoreTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Cache/MemoizedTaggedCacheTest.hack
	DB_CONNECTION=sqlite LARA_NESTED_MEMBER_TRANSPORT=redis "$(HHVM_BIN)" $(HHBC_FLAGS) tests/nested_batches.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Http/ThrottleRequestsWithRedisTest.hack
	TEST_LARAVEL_REDIS=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/laravel/Integration/Queue/RateLimitedWithRedisTest.hack

.PHONY: test-redis-tls
test-redis-tls: hhbc
	"$(HHVM_BIN)" $(HHBC_FLAGS) tests/redis_tls.hack

.PHONY: test-s3
test-s3: hhbc
	FILESYSTEM_DISK=s3 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/s3.hack

.PHONY: test-sqs
test-sqs: hhbc
	QUEUE_CONNECTION=sqs SQS_VISIBILITY_TIMEOUT=1 SQS_OVERFLOW_ENABLED=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/sqs.hack

.PHONY: test-search
test-search: hhbc
	SEARCH_QUEUE=1 "$(HHVM_BIN)" $(HHBC_FLAGS) tests/search_engine.hack

.PHONY: realtime
realtime:
	docker compose -f compose.realtime.yml up realtime
