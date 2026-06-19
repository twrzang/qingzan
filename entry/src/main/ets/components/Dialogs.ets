import { Api, AppConstants } from 'common';
import { promptAction } from '@kit.ArkUI';

/**
 * 问题反馈（弹窗）：PRD 仅要求提示邮箱，这里额外提供应用内提交（走 /api/v1/feedback）。
 */
@CustomDialog
export struct FeedbackDialog {
  controller: CustomDialogController;
  @State content: string = '';
  @State submitting: boolean = false;

  build() {
    Column({ space: 14 }) {
      Text('问题反馈').fontSize(17).fontWeight(FontWeight.Bold)
      Text(`请发邮件至 ${AppConstants.FEEDBACK_EMAIL}`)
        .fontSize(13)
        .fontColor('#666666')
      TextArea({ placeholder: '也可以直接在这里描述问题…', text: this.content })
        .height(100)
        .onChange((value: string) => {
          this.content = value;
        })
      Row({ space: 12 }) {
        Button('取消')
          .layoutWeight(1)
          .backgroundColor('#EEEEEE')
          .fontColor('#666666')
          .onClick(() => {
            this.controller.close();
          })
        Button(this.submitting ? '提交中…' : '提交')
          .layoutWeight(1)
          .backgroundColor(AppConstants.BRAND_COLOR)
          .onClick(async () => {
            if (this.content.trim().length === 0 || this.submitting) {
              return;
            }
            this.submitting = true;
            try {
              await Api.submitFeedback(this.content.trim(), '');
              promptAction.showToast({ message: '反馈已提交，感谢支持！' });
              this.controller.close();
            } catch (e) {
              promptAction.showToast({ message: '提交失败，请稍后重试' });
            } finally {
              this.submitting = false;
            }
          })
      }
    }
    .padding(20)
    .width('85%')
    .borderRadius(16)
    .backgroundColor(Color.White)
  }
}

/**
 * 联系客服（弹窗）
 */
@CustomDialog
export struct ContactDialog {
  controller: CustomDialogController;

  build() {
    Column({ space: 14 }) {
      Text('联系客服').fontSize(17).fontWeight(FontWeight.Bold)
      Text(`客服联系方式：\n邮箱 ${AppConstants.SERVICE_EMAIL}`)
        .fontSize(14)
        .fontColor('#666666')
        .textAlign(TextAlign.Center)
      Button('我知道了')
        .width('60%')
        .backgroundColor(AppConstants.BRAND_COLOR)
        .onClick(() => {
          this.controller.close();
        })
    }
    .padding(20)
    .width('80%')
    .borderRadius(16)
    .backgroundColor(Color.White)
  }
}
