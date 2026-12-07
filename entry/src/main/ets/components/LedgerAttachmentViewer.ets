import { ImageViewerAdapter, ImageViewerItemView, ImageViewerPageParams, ImageViewerSpec, PhotoViewModel }
  from '@hxa-atpc/multiloaderimageviewer';
import { LedgerAttachment } from '../domain/model/LedgerAttachment';

@Observed
export class LedgerAttachmentActions {
  readonly copy: (attachment: LedgerAttachment) => void;
  readonly save: (attachment: LedgerAttachment) => void;
  preparingAttachmentId: string = '';

  constructor(copy: (attachment: LedgerAttachment) => void, save: (attachment: LedgerAttachment) => void) {
    this.copy = copy;
    this.save = save;
  }
}

@Component
export struct GallerySaveOverlay {
  @ObjectLink actions: LedgerAttachmentActions;
  @Prop attachmentId: string = '';
  @Prop compact: boolean = false;

  build() {
    Stack() {
      if (this.attachmentId.length > 0 && this.actions.preparingAttachmentId === this.attachmentId) {
        Column({ space: 8 }) {
          LoadingProgress().width(this.compact ? 22 : 30).height(this.compact ? 22 : 30)
            .color($r('app.color.xq_font_on_primary')).accessibilityLevel('no')
          if (!this.compact) {
            Text($r('app.string.attachment_gallery_preparing')).fontSize('14fp')
              .fontColor($r('app.color.xq_font_on_primary'))
          }
        }.width('100%').height('100%').justifyContent(FlexAlign.Center)
          .backgroundColor('#88000000')
          .accessibilityText($r('app.string.attachment_gallery_preparing'))
      }
    }.hitTestBehavior(HitTestMode.None)
  }
}

export class LedgerAttachmentViewerSession {
  readonly attachments: LedgerAttachment[];
  readonly actions: LedgerAttachmentActions;
  readonly menuOptions: ContextMenuOptions;
  readonly publicLinkHashes: string[];

  constructor(attachments: LedgerAttachment[], actions: LedgerAttachmentActions, menuOptions: ContextMenuOptions,
    publicLinkHashes: string[]) {
    this.attachments = attachments;
    this.actions = actions;
    this.menuOptions = menuOptions;
    this.publicLinkHashes = publicLinkHashes;
  }
}

@Builder
export function attachmentActionsMenu(attachment: LedgerAttachment, actions: LedgerAttachmentActions,
  hasPublicLink: boolean) {
  if (hasPublicLink || attachment.mimeType !== 'application/pdf') {
    Menu() {
      if (hasPublicLink) {
        MenuItem({ startIcon: $r('app.media.lucide_copy1'), content: $r('app.string.attachment_copy_link') })
          .contentFontColor($r('app.color.xq_font_emphasize')).onClick(() => { actions.copy(attachment); })
      }
      if (attachment.mimeType !== 'application/pdf') {
        MenuItem({ startIcon: $r('app.media.lucide_download1'), content: $r('app.string.attachment_save_gallery') })
          .contentFontColor($r('app.color.xq_font_emphasize')).onClick(() => { actions.save(attachment); })
      }
    }
  }
}

@Builder
export function ledgerAttachmentViewer(params: ImageViewerPageParams) {
  LedgerAttachmentViewer({
    session: ImageViewerSpec.getInstance().extras['ledgerAttachments'] as LedgerAttachmentViewerSession,
    closeViewer: params.closeViewer
  })
}

@Component
struct LedgerAttachmentViewer {
  session: LedgerAttachmentViewerSession | undefined = undefined;
  closeViewer: () => void = () => {};
  @State private index: number = ImageViewerSpec.getInstance().position;
  @State private disableSwipe: boolean = false;
  private readonly adapter: ImageViewerAdapter = new ImageViewerAdapter(ImageViewerSpec.getInstance().listData);
  private readonly models: PhotoViewModel[] = ImageViewerSpec.getInstance().listData.map(() => new PhotoViewModel());

  aboutToAppear(): void {
    this.adapter.setOnItemClickListener({ onClick: () => { this.closeViewer(); } });
  }

  private changePage(index: number): void {
    this.models[this.index]?.reset();
    this.index = index;
    this.disableSwipe = this.models[index]?.isDisableSwipe ?? false;
  }

  @Builder
  private pageMenu(index: number) {
    if (this.session !== undefined) {
      attachmentActionsMenu(this.session.attachments[index], this.session.actions,
        this.session.publicLinkHashes.includes(this.session.attachments[index].sha256))
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Swiper() {
        ForEach(this.models, (model: PhotoViewModel, index: number) => {
          Stack() {
            ImageViewerItemView({ model: model, adapter: this.adapter, index: index, currentSharedIndex: this.index,
              itemModel: this.adapter.getItem(index), onDisableSwipeChanged: (disabled: boolean) => {
                if (index === this.index) { this.disableSwipe = disabled; }
              } })
            if (this.session !== undefined) {
              GallerySaveOverlay({ actions: this.session.actions, attachmentId: this.session.attachments[index].id })
            }
          }.width('100%').height('100%')
            .bindContextMenu(() => { this.pageMenu(index); }, ResponseType.LongPress, this.session?.menuOptions)
        }, (_model: PhotoViewModel, index: number) => index.toString())
      }.width('100%').height('100%').index(this.index).loop(false).indicator(false)
        .disableSwipe(this.disableSwipe).effectMode(EdgeEffect.Spring).cachedCount(1)
        .onChange((index: number) => { this.changePage(index); })
      if (this.models.length > 1) {
        Text((this.index + 1).toString() + '/' + this.models.length.toString())
          .fontSize(ImageViewerSpec.getInstance().themeConfig.indicatorTextSize)
          .fontColor(ImageViewerSpec.getInstance().themeConfig.indicatorTextColor)
          .margin({ bottom: ImageViewerSpec.getInstance().themeConfig.indicatorMarginBottom })
          .hitTestBehavior(HitTestMode.None)
      }
    }.width('100%').height('100%')
  }
}
