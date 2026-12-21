// @ts-check
// Note: type annotations allow type checking and IDEs autocompletion

import { topbarBannerReservationScript } from '@swmansion/t-rex-ui/topbar-banner';
import { TOP_BAR_BANNER } from './src/components/topbarBanner.config.ts';

const path = require('path');
const webpack = require('webpack');

// Interactive examples import the library's web build directly from the
// monorepo (this docs folder is a standalone yarn project that does not
// depend on the workspace package). Alias the bare specifier to the
// prebuilt web bundle so `EnrichedMarkdownText` renders live in the browser.
// KaTeX is a real docs dependency so the `latexMath` playground renders math:
// the client module `src/clientModules/katexStyles.ts` loads its stylesheet and
// passes it to the library with `registerKaTeX`.
const enrichedMarkdownWebEntry = path.resolve(
  __dirname,
  '../packages/react-native-enriched-markdown/lib/module/index.web.js',
);
const enrichedMarkdownHighlightDir = path.resolve(
  __dirname,
  '../packages/react-native-enriched-markdown/web-highlight',
);

const lightCodeTheme = require('./src/theme/CodeBlock/highlighting-light.js');
const darkCodeTheme = require('./src/theme/CodeBlock/highlighting-dark.js');

const baseUrl = '/enriched-markdown/';

const firstBannerZone = TOP_BAR_BANNER.zones[0];
const bannerReservationHeadTags = firstBannerZone
  ? [
      {
        tagName: 'script',
        attributes: { type: 'text/javascript' },
        innerHTML: topbarBannerReservationScript(
          firstBannerZone.zoneId,
          firstBannerZone.contentId,
          TOP_BAR_BANNER.hiddenPaths,
        ),
      },
    ]
  : [];

/** @type {import('@docusaurus/types').Config} */
const config = {
  title: 'Enriched Markdown',
  favicon: 'img/favicon.png',

  url: 'https://docs.swmansion.com',

  baseUrl,

  organizationName: 'software-mansion',
  projectName: 'enriched-markdown',
  onBrokenLinks: 'throw',
  onBrokenAnchors: 'throw',
  markdown: {
    hooks: {
      onBrokenMarkdownLinks: 'throw',
    },
    mermaid: true,
  },

  themes: ['@docusaurus/theme-mermaid'],

  i18n: {
    defaultLocale: 'en',
    locales: ['en'],
  },

  presets: [
    [
      'classic',
      /** @type {import('@docusaurus/preset-classic').Options} */
      ({
        docs: {
          routeBasePath: '/',
          breadcrumbs: false,
          sidebarPath: require.resolve('./sidebars.js'),
          // Categories are non-collapsible by default; the per-platform
          // sections opt back in via `collapsible: true` in their
          // `_category_.json` so they render as collapsible ("burger") groups.
          sidebarCollapsible: false,
          exclude: [
            '**/_*.{js,jsx,ts,tsx,md,mdx}',
            '**/_*/**',
            '**/*.test.{js,jsx,ts,tsx}',
            '**/__tests__/**',
          ],
          editUrl:
            'https://github.com/software-mansion/enriched-markdown/edit/main/docs/',
          lastVersion: 'current',
        },
        theme: {
          customCss: require.resolve('./src/css/index.css'),
        },
      }),
    ],
  ],

  headTags: [
    // Docusaurus renders the `favicon` link through Helmet (client-side only),
    // so the dev server's HTML ships without it and the browser falls back to
    // requesting `/favicon.ico` at the origin root - which the dev server
    // answers with the SPA HTML. Emitting the tag here puts it in the initial
    // markup in dev and prod alike. `headTags` hrefs are not baseUrl-prefixed
    // automatically, hence the explicit prefix.
    {
      tagName: 'link',
      attributes: {
        rel: 'icon',
        type: 'image/png',
        href: `${baseUrl}img/favicon.png`,
      },
    },
    ...bannerReservationHeadTags,
  ],

  clientModules: [
    require.resolve('./src/clientModules/topbarBannerRefresh.ts'),
    require.resolve('./src/clientModules/katexStyles.ts'),
  ],

  plugins: [
    process.env.NODE_ENV === 'production' && [
      '@docusaurus/plugin-google-tag-manager',
      {
        containerId: 'GTM-N5QK8TMT',
      },
    ],
    function enrichedMarkdownAliasPlugin() {
      return {
        name: 'enriched-markdown-web-alias',
        configureWebpack(config) {
          return {
            plugins: [
              // react-native-web, which the examples' React Native primitives
              // run on, references the `__DEV__` global that Metro/babel
              // injects but webpack does not. The library itself needs none of
              // this configuration.
              new webpack.DefinePlugin({
                __DEV__: JSON.stringify(config.mode !== 'production'),
              }),
            ],
            resolve: {
              alias: {
                // For the examples' View/Text/Pressable primitives; the
                // library's web build does not import react-native.
                'react-native$': 'react-native-web',
                'react-native-enriched-markdown$': enrichedMarkdownWebEntry,
                'react-native-enriched-markdown/web-highlight':
                  enrichedMarkdownHighlightDir,
              },
            },
          };
        },
      };
    },
  ].filter(Boolean),

  themeConfig:
    /** @type {import('@docusaurus/preset-classic').ThemeConfig} */
    ({
      image: 'img/og-image.png',
      metadata: [
        { name: 'og:image:width', content: '1200' },
        { name: 'og:image:height', content: '630' },
      ],
      colorMode: {
        respectPrefersColorScheme: true,
      },
      navbar: {
        hideOnScroll: false,
        logo: {
          alt: 'Enriched Markdown logo',
          src: 'img/logo.svg',
          srcDark: 'img/logo-dark.svg',
        },
        items: [
          {
            to: '/getting-started',
            label: 'Docs',
            position: 'right',
          },
          {
            href: 'https://github.com/software-mansion/enriched-markdown/',
            position: 'right',
            className: 'header-github',
            'aria-label': 'GitHub repository',
          },
        ],
      },
      footer: {
        style: 'light',
        links: [],
        copyright:
          'All trademarks and copyrights belong to their respective owners.',
      },
      prism: {
        theme: lightCodeTheme,
        darkTheme: darkCodeTheme,
        additionalLanguages: ['bash', 'diff', 'json', 'mermaid'],
      },
      // TODO: replace placeholders with real DocSearch credentials once
      // Algolia approval lands. Required so preset-classic activates
      // @docusaurus/theme-search-algolia and `@theme/SearchTranslations`
      // alias resolves during build.
      algolia: {
        appId: 'PLACEHOLDER_APP_ID',
        apiKey: 'PLACEHOLDER_API_KEY',
        indexName: 'react-native-enriched-markdown',
      },
    }),
};

module.exports = config;
