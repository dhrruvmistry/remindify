{{flutter_js}}
{{flutter_build_config}}
_flutter.loader.load({
  onEntrypointLoaded: async (entry) => {
    const engine = await entry.initializeEngine({ hostElement: document.querySelector('#app') });
    await engine.runApp();
    document.body.classList.add('ready');
  },
});
