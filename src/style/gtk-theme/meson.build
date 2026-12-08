gtk_theme_dir = get_option('datadir') / 'themes' / 'Singularity'

gtk_theme_build = find_program('build-theme.py')

gtk_theme_sources = files(
  'build-theme.py',
  'gtk3-compat.css',
  '../palette.json',
  '../sheets/style.css',
  '../sheets/style.dark.css',
  '../sheets/style.light.css',
  '../sheets/button-defaults.css',
  '../sheets/singularity-button.css',
  '../sheets/high-contrast.css',
  '../accent.css',
  '../accent-switch.css',
)

foreach variant: ['light', 'dark', 'hc', 'hc-dark']
  custom_target('Singularity GTK 4 theme ' + variant,
    output: 'singularity-@0@.css'.format(variant),
    command: [gtk_theme_build, variant, '@OUTPUT@'],
    depend_files: gtk_theme_sources,
    build_by_default: true,
    install: true,
    install_dir: gtk_theme_dir / 'gtk-4.0',
  )
endforeach

install_data(
  'gtk-4.0/gtk.css',
  'gtk-4.0/gtk-dark.css',
  'gtk-4.0/gtk-hc.css',
  'gtk-4.0/gtk-hc-dark.css',
  install_dir: gtk_theme_dir / 'gtk-4.0',
)

foreach variant: ['light', 'dark']
  custom_target('Singularity GTK 3 theme ' + variant,
    output: variant == 'light' ? 'gtk.css' : 'gtk-dark.css',
    command: [gtk_theme_build, 'gtk3-' + variant, '@OUTPUT@'],
    depend_files: gtk_theme_sources,
    build_by_default: true,
    install: true,
    install_dir: gtk_theme_dir / 'gtk-3.0',
  )
endforeach

install_data('index.theme', install_dir: gtk_theme_dir)
