// @ts-check
import { defineConfig } from 'astro/config';
import starlight from '@astrojs/starlight';

// https://astro.build/config
export default defineConfig({
	site: 'https://mtc-morethancode.github.io',
	base: '/flutter_commander',
	integrations: [
		starlight({
			title: 'flutter_commander',
			logo: {
				src: './src/assets/logo.png',
			},
			favicon: '/favicon.png',
			social: [
				{ icon: 'github', label: 'GitHub', href: 'https://github.com/mtc-morethancode/flutter_commander' },
			],
			sidebar: [
				{
					label: 'Getting Started',
					items: [
						{ label: 'Overview & Quickstart', slug: 'getting-started/quickstart' },
						{ label: 'Engineering Excellence (TDD & AI)', slug: 'getting-started/engineering-excellence' },
					],
				},
				{
					label: 'Core Architecture',
					items: [
						{ label: 'Architecture & Concepts', slug: 'core/architecture' },
						{ label: 'Declarative Concurrency', slug: 'core/concurrency' },
						{ label: 'Production Recipes (go_router, dio, get_it)', slug: 'guides/recipes' },
					],
				},
				{
					label: 'Features & Mixins',
					items: [
						{ label: 'Two-Tier Testing', slug: 'features/testing' },
						{ label: 'State Persistence', slug: 'features/saved-state' },
						{ label: 'Time-Travel & Undo/Redo', slug: 'features/undo-redo' },
						{ label: 'Observability & DevTools', slug: 'features/telemetry' },
						{ label: 'Static Analysis (commander_lint)', slug: 'features/lint' },
					],
				},
				{
					label: 'Migration & Comparison',
					items: [
						{ label: 'Architectural Comparison', slug: 'migration/comparison' },
						{ label: 'Migrating from v1.x to v2.0', slug: 'migration/v1-to-v2' },
						{ label: 'Migrating from BLoC', slug: 'migration/from-bloc' },
						{ label: 'Migrating from Riverpod', slug: 'migration/from-riverpod' },
						{ label: 'Universal Migration Guide', slug: 'migration/universal-guide' },
					],
				},
			],
		}),
	],
});
