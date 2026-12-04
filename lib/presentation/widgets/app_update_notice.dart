import 'package:flutter/material.dart';

import '../../data/services/app_update_controller.dart';

class AppUpdateNotice extends StatelessWidget {
  const AppUpdateNotice({super.key, required this.controller});

  final AppUpdateController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (!controller.showNotice) return const SizedBox.shrink();
        final downloading = controller.status == AppUpdateStatus.downloading;
        final installing = controller.status == AppUpdateStatus.installing;
        final ready = controller.status == AppUpdateStatus.downloaded;
        final colors = Theme.of(context).colorScheme;
        return Material(
          color: colors.secondaryContainer,
          child: SafeArea(
            top: false,
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          controller.error ??
                              (ready
                                  ? 'Update ready'
                                  : downloading
                                  ? 'Downloading update'
                                  : installing
                                  ? 'Installing update'
                                  : 'Update available'),
                          style: Theme.of(context).textTheme.bodyMedium
                              ?.copyWith(color: colors.onSecondaryContainer),
                        ),
                        if ((downloading || installing) &&
                            controller.error == null)
                          const Padding(
                            padding: EdgeInsets.only(top: 8),
                            child: LinearProgressIndicator(),
                          )
                        else
                          Wrap(
                            spacing: 8,
                            children: [
                              TextButton(
                                onPressed: controller.busy
                                    ? null
                                    : controller.act,
                                child: Text(controller.actionLabel),
                              ),
                              TextButton(
                                onPressed: controller.dismiss,
                                child: const Text('Later'),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                  if (downloading || installing)
                    IconButton(
                      tooltip: 'Hide update progress',
                      onPressed: controller.dismiss,
                      icon: const Icon(Icons.close),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
